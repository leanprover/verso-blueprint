import VersoBlueprint.Attribute
import VersoBlueprint.Informal.Code
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Vbp
import VersoBlueprint.VbpMain
import VersoBlueprintTests.BlueprintRealizations
import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.Vbp

open Lean
open Informal.Graph

abbrev ManifestFile := Informal.PreviewManifest.File
abbrev HtmlCacheFile := Informal.PreviewManifest.HtmlCache.File
abbrev PersistedFiles := Informal.PreviewManifest.PersistedFiles
abbrev RelatedEntry := Informal.PreviewManifest.RelatedEntry

private def executeQuery (manifest : ManifestFile) (args : List String) : Except String Json :=
  match VersoBlueprint.Vbp.parseQueryPlan args with
  | .ok none => .ok VersoBlueprint.Vbp.querySelectorsJson
  | .ok (some plan) => .ok (plan.run manifest)
  | .error err => .error err

private def persistedFiles (manifest : ManifestFile) (htmlCache : HtmlCacheFile) :
    PersistedFiles :=
  { manifest, htmlCache }

private def label (value : String) : Name :=
  Name.mkSimple value

private def related (value title key : String) : RelatedEntry :=
  {
    label := label value
    title := title
    previewKey := Informal.PreviewKey.ofString? key
    dependencies := #[{ facet := .statement }]
  }

private def relatedWithoutPreview (value title : String) : RelatedEntry :=
  {
    label := label value
    title := title
    href := some s!"{value}/"
    dependencies := #[{ facet := .statement }]
  }


-- Fixtures list the intended metadata resource first for each label.
private def withNodeRows (file : ManifestFile)
    (assessmentFor : Name → Option Informal.Validation.NodeAssessment := fun _ => none) : ManifestFile := Id.run do
  let mut seen : NameSet := {}
  let mut nodes : Array Informal.PreviewManifest.NodeRow := #[]
  for entry in file.previews do
    unless entry.isBlueprintNodeTarget && !seen.contains entry.label do continue
    seen := seen.insert entry.label
    nodes := nodes.push {
      label := entry.label, primaryKey := some entry.key, assessment := assessmentFor entry.label }
  return { file with nodes }

private def metadataAssessment (name : Name) : Option Informal.Validation.NodeAssessment :=
  if name == label "zeta_statement" then some { statement := some .unfinished }
  else if name == label "alpha_statement" then some { statement := some .missing }
  else if name == label "proof_statement" then some { statement := some .complete, proof := some .unfinished }
  else none

private def sampleManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:addition_spec:statement"
      targetKind := .block
      label := label "addition_spec"
      facet := .statement
      kind := some .definition
      title := "Definition 1"
      usedBy := #[related "addition_assoc" "Theorem 2" "informal:addition_assoc:statement"]
      tags := #["starter"]
    },
    {
      key := "informal:addition_assoc:statement"
      targetKind := .block
      label := label "addition_assoc"
      facet := .statement
      kind := some .theorem
      title := "Theorem 2"
      statementUses := #[{ label := label "addition_spec" }]
      uses := #[related "addition_spec" "Definition 1" "informal:addition_spec:statement"]
      leanCodePreviewKeys := #["lean:Nat.add_assoc"]
      ownerDisplayName := some "Project Author"
      tags := #["starter", "arithmetic"]
      priority := some "high"
      effort := some "small"
    },
    {
      key := "lean:Nat.add_assoc"
      targetKind := .leanDecl
      label := label "Nat.add_assoc"
      facet := .statement
      title := "Nat.add_assoc"
    }
  ]
}

private def sampleExternalManifest : ManifestFile := withNodeRows {
  previews := sampleManifest.previews.push {
    key := Informal.PreviewManifest.externalMarkupEntryKey (label "external_bodyless")
    targetKind := .externalMarkup
    label := label "external_bodyless"
    facet := .statement
    kind := some .corollary
    title := "Corollary 3"
    statementUses := #[{ label := label "addition_spec" }]
    uses := #[related "addition_spec" "Definition 1" "informal:addition_spec:statement"]
    leanCodePreviewKeys := #["lean:Nat.mul_assoc"]
    ownerDisplayName := some "Source Author"
    tags := #["external-source", "starter"]
    priority := some "medium"
  }
}

private def sampleInlineCodeManifest : ManifestFile := withNodeRows {
  previews := sampleManifest.previews.push {
    key := "informal:inline_code_label:statement"
    targetKind := .block
    label := label "inline_code_label"
    facet := .statement
    kind := some .definition
    title := "Inline code label"
    leanCodePreviewKeys := #["Informal.LeanCodePreview.Inline.inline_code_block"]
    codeData := some { literateDeclarations := {
      definedDefs := #[{
        kind := .defn
        name := Name.str (Name.str .anonymous "Inline") "localDef"
      }]
    } }
  }
}

private def sampleEmptyRelationManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:relation_source:statement"
      targetKind := .block
      label := label "relation_source"
      facet := .statement
      kind := some .theorem
      title := "Theorem 1"
      uses := #[relatedWithoutPreview "relation_target" "Target without preview"]
    }
  ]
}

private def sampleEmptyRelationCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:relation_source:statement", html? := some "<div>relation source</div>" }
  ]
}

private def sampleGroupManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:group_member:statement"
      targetKind := .block
      label := label "group_member"
      facet := .statement
      kind := some .theorem
      title := "Group member"
      parent := some (label "sample_group")
      parentTitle := some "Sample group"
    },
    {
      key := "informal:group_peer:statement"
      targetKind := .block
      label := label "group_peer"
      facet := .statement
      kind := some .theorem
      title := "Group peer"
      parent := some (label "sample_group")
      parentTitle := some "Sample group"
    }
  ]
  groups := #[{
    label := label "sample_group"
    title := "Sample group"
    declared := true
    entries := #[
      relatedWithoutPreview "group_member" "Group member",
      relatedWithoutPreview "group_peer" "Group peer"
    ]
  }]
}

private def sampleGroupCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:group_member:statement", html? := some "<div>group member</div>" },
    { key := "informal:group_peer:statement", html? := some "<div>group peer</div>" }
  ]
}

private def sampleExternalGroupManifest : ManifestFile := withNodeRows {
  sampleGroupManifest with
    previews := sampleGroupManifest.previews.map fun entry =>
      if entry.label == label "group_member" then
        {
          entry with
            key := Informal.PreviewManifest.externalMarkupEntryKey entry.label
            targetKind := .externalMarkup
        }
      else
        entry
}

private def sampleExternalGroupCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:group_peer:statement", html? := some "<div>group peer</div>" }
  ]
}

private def sampleSemanticOnlyExternalManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := Informal.PreviewManifest.externalMarkupEntryKey (label "semantic_only_external")
      targetKind := .externalMarkup
      label := label "semantic_only_external"
      facet := .statement
      kind := some .theorem
      title := "Semantic-only external theorem"
    }
  ]
}

private def sampleSemanticOnlyExternalCache : HtmlCacheFile := {
  entries := #[]
}

private def sampleCacheOnlyRelationManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:relation_source:statement"
      targetKind := .block
      label := label "relation_source"
      facet := .statement
      kind := some .theorem
      title := "Theorem 1"
      uses := #[related "cache_only_relation" "Cache-only relation" "informal:cache_only_relation:statement"]
    }
  ]
}

private def sampleCacheOnlyRelationCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:relation_source:statement", html? := some "<div>relation source</div>" },
    { key := "informal:cache_only_relation:statement", html? := some "<div>cache only</div>" }
  ]
}

private def sampleUnfinalizedReferenceManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:reference_source:statement"
      targetKind := .block
      label := label "reference_source"
      facet := .statement
      kind := some .theorem
      title := "Reference source"
      parent := some (label "reference_group")
      parentTitle := some "Reference group"
      leanCodePreviewKeys := #[
        "lean:Valid",
        "lean:MissingManifest",
        "lean:MissingCache"
      ]
      uses := #[
        related "valid_target" "Valid target" "informal:valid_target:statement",
        related "cache_only_target" "Cache-only target" "informal:cache_only_target:statement",
        related "missing_cache_target" "Missing-cache target" "informal:missing_cache_target:statement"
      ]
      usedBy := #[
        related "valid_target" "Valid target" "informal:valid_target:statement",
        related "cache_only_target" "Cache-only target" "informal:cache_only_target:statement",
        related "missing_cache_target" "Missing-cache target" "informal:missing_cache_target:statement"
      ]
    },
    {
      key := "informal:valid_target:statement"
      targetKind := .block
      label := label "valid_target"
      facet := .statement
      kind := some .definition
      title := "Valid target"
    },
    {
      key := "informal:missing_cache_target:statement"
      targetKind := .block
      label := label "missing_cache_target"
      facet := .statement
      kind := some .definition
      title := "Missing-cache target"
    },
    {
      key := "lean:Valid"
      targetKind := .leanDecl
      label := label "Valid"
      facet := .statement
      title := "Valid"
    },
    {
      key := "lean:MissingCache"
      targetKind := .leanDecl
      label := label "MissingCache"
      facet := .statement
      title := "MissingCache"
    }
  ]
  groups := #[{
    label := label "reference_group"
    title := "Reference group"
    declared := true
    entries := #[
      related "valid_target" "Valid target" "informal:valid_target:statement",
      related "cache_only_target" "Cache-only target" "informal:cache_only_target:statement",
      related "missing_cache_target" "Missing-cache target" "informal:missing_cache_target:statement"
    ]
  }]
}

private def sampleUnfinalizedReferenceCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:reference_source:statement", html? := some "<div>reference source</div>" },
    { key := "informal:valid_target:statement", html? := some "<div>valid target</div>" },
    { key := "informal:cache_only_target:statement", html? := some "<div>cache only target</div>" },
    { key := "lean:Valid", html? := some "<pre>Valid</pre>" }
  ]
}

private def sampleCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:addition_spec:statement", html? := some "<div>addition spec</div>" },
    { key := "informal:addition_assoc:statement", html? := some "<div>addition assoc</div>" },
    { key := "lean:Nat.add_assoc", html? := some "<pre>Nat.add_assoc</pre>" }
  ]
}

private def finishNative (node role : Name) : Informal.Frontier.ActionRow :=
  let realization : Informal.Realizations.RealizationKey := ⟨node, `blueprintFixtures, `lean, role⟩
  let object : Informal.Realizations.ObjectKey := ⟨⟨some `lean, `blueprintFixtures⟩, "testDeclaration"⟩
  { action := .finishNative ⟨.declaration realization object, role⟩, anchors := #[realization] }

private def sampleMetadataManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:zeta_statement:statement"
      targetKind := .block
      label := label "zeta_statement"
      facet := .statement
      title := "Zeta"
      ownerDisplayName := some "Zed"
      tags := #["zeta", "alpha"]
    },
    {
      key := "informal:alpha_statement:statement"
      targetKind := .block
      label := label "alpha_statement"
      facet := .statement
      title := "Alpha"
      ownerDisplayName := some "Alpha"
      tags := #["beta"]
    },
    {
      key := "informal:proof_statement:statement"
      targetKind := .block
      label := label "proof_statement"
      facet := .statement
      kind := some .theorem
      title := "Proof statement"
    }
  ]
  frontier := { actions := #[
    finishNative (label "zeta_statement") `statement,
    finishNative (label "proof_statement") `proof,
    finishNative (label "unrendered_helper") `implementation
  ] }
} metadataAssessment

private def jsonField? (json : Json) (field : String) : Option Json :=
  match json.getObjVal? field with
  | .ok value => some value
  | .error _ => none

private def jsonStringField? (json : Json) (field : String) : Option String :=
  match json.getObjValAs? String field with
  | .ok value => some value
  | .error _ => none

private def jsonBoolField? (json : Json) (field : String) : Option Bool :=
  match json.getObjValAs? Bool field with
  | .ok value => some value
  | .error _ => none

private def jsonNullField (json : Json) (field : String) : Bool :=
  match jsonField? json field with
  | some .null => true
  | _ => false

private def jsonNatField? (json : Json) (field : String) : Option Nat :=
  match json.getObjValAs? Nat field with
  | .ok value => some value
  | .error _ => none

private def jsonArrayField? (json : Json) (field : String) : Option (Array Json) :=
  match jsonField? json field with
  | some (.arr values) => some values
  | _ => none

private def jsonHasApiStability (json : Json) : Bool :=
  jsonStringField? json "apiStability" == some VersoBlueprint.Vbp.apiStability

private def jsonArrayContainsString (values : Array Json) (expected : String) : Bool :=
  values.any (fun
    | .str value => value == expected
    | _ => false)

private def jsonArrayHasStringField (values : Array Json) (field expected : String) : Bool :=
  values.any (fun json => jsonStringField? json field == some expected)

private def jsonArrayHasNullField (values : Array Json) (field : String) : Bool :=
  values.any (fun json => jsonNullField json field)

/-- info: true -/
#guard_msgs in
#eval
  -- MOCK transport fixture only: these values do not report provider or kernel success.
  let check (assessment : Informal.Validation.NodeAssessment)
      (expectedMark : String × String)
      (kind : Informal.Data.NodeKind := .theorem) : Bool :=
    let statementSource : Informal.BlockCodeData := { externalDecls := #[{
      (Informal.Data.ExternalRef.ofName `truthDecl) with
        kind := if kind == .definition then .defn else .thm, provedStatus := some .proved }] }
    let proofSource : Informal.BlockCodeData := { literateDeclarations := { definedTheorems := #[{
      kind := .thm
      name := `truthDecl, provedStatus := .proved }] } }
    let source := statementSource.append proofSource
    let heading := Informal.CodeSummary.renderParts {
      kind, label := label "truth", count := 1, codeData := some source, assessment := some assessment }
      { source := some source } (fun _ => none)
    let manifest : ManifestFile := withNodeRows { previews := #[
      { key := "informal:truth:statement", targetKind := .block, label := label "truth",
        facet := .statement, kind := some kind, title := "Truth", codeData := some statementSource },
      { key := "informal:truth:proof", targetKind := .block, label := label "truth",
        facet := .proof, kind := some kind, title := "Proof", codeData := some proofSource }
    ] } (fun _ => some assessment)
    match executeQuery manifest ["status", "truth"] with
    | .error _ => false
    | .ok json =>
      match jsonField? json "validation", jsonArrayField? json "sourceDeclarationSnapshots" with
      | some validation, some rows =>
        let checks := #[
          jsonStringField? json "asOf" == some "captured-build",
          jsonBoolField? validation "captured" == some true,
          jsonBoolField? validation "axiomLike" == some assessment.axiomLike,
          jsonField? validation "standing" == some (Json.mkObj [
            ("statement", toJson assessment.statement), ("implementation", toJson assessment.implementation),
            ("proof", toJson assessment.proof)]),
          (jsonField? validation "details").isNone,
          (jsonArrayField? validation "sourceDiagnostics") == some #[],
          rows.size == 2, rows.all (fun row =>
            (jsonField? row "sourceSnapshotStatus").isSome && (jsonField? row "status").isNone),
          (match heading.statusMark with
           | some mark => (mark.classSuffix, mark.symbol) == expectedMark &&
               mark.title.contains assessment.leanRequirementMessage
           | none => false),
          jsonArrayHasStringField rows "facet" "statement",
          jsonArrayHasStringField rows "facet" "proof"]
        checks.all id
      | _, _ => false
  check { statement := some .complete, proof := some .waiting } ("requirements_open", "◐") &&
    check { statement := some .complete, proof := some .unfinished } ("warning", "⚠") &&
    check { proof := some .complete } ("proved", "✓") &&
    check { statement := some .complete, proof := some .complete } ("proved", "✓") &&
    check { statement := some .complete, implementation := some .waiting } ("requirements_open", "◐") .definition &&
    (match executeQuery sampleManifest ["status", "addition_assoc"] with
     | .ok json =>
         match jsonField? json "validation" with
         | some validation => jsonStringField? json "asOf" == some "uncaptured" &&
             jsonBoolField? validation "captured" == some false
         | none => false
     | .error _ => false)

section WhyNotComplete
open Informal.RealizationDisplay

/-- A Lean proof whose own check passes but waits on another node's unfinished proof. -/
private def waitingDisplay : Node :=
  let ref (node declaration : String) : RequirementRef :=
    { key := ⟨.declaration ⟨node.toName, `P, `lean, `proof⟩ ⟨.forSystem `lean `P, declaration⟩, `proof⟩
      node, kind := "declaration", subject := "lean.proof", declaration, name := "proof" }
  let proofRef := ref "addition_assoc" "assoc"
  let specRef := ref "addition_spec" "spec"
  let proof : Requirement :=
    { ref := proofRef, name := "proof", kind := "check", status := .blocked, localStatus := .complete,
      waitsOn := #[specRef] }
  let spec : Requirement :=
    { ref := specRef, name := "proof", kind := "check", status := .pending, localStatus := .pending,
      reasons := #[{ code := "check-not-passed", message := "Lean found sorry in its proof." }] }
  let realization : Realization := {
    key := ⟨`addition_assoc, `P, `lean, `proof⟩, system := some `lean
    slug := "lean.proof", language := "lean", project := "P", role := "proof", standing := .waiting
    requirements := #[proof] }
  { realizations := #[realization], prerequisites := #[spec] }

-- `why-not-complete` follows what a requirement waits on to where it ends, and starts there.
/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let withDisplay (row : Informal.PreviewManifest.NodeRow) :=
      if row.label == Name.mkSimple "addition_assoc" then { row with realizations := waitingDisplay } else row
    let manifest := { sampleManifest with nodes := sampleManifest.nodes.map withDisplay }
    match executeQuery manifest ["why-not-complete", "addition_assoc"] with
    | .ok json =>
      match (json.getObjValAs? (Array Json) "explanations").toOption with
      | some #[explanation] =>
        (explanation.getObjValAs? String "name").toOption == some "lean.proof" &&
        (explanation.getObjValAs? String "standing").toOption == some "waiting" &&
        ((explanation.getObjValD "causes").getArrVal? 0 |>.toOption |>.bind fun cause =>
          ((cause.getObjValD "ref").getObjValAs? String "node").toOption) == some "addition_spec" &&
        ((explanation.getObjValD "start").getObjValAs? String "node").toOption == some "addition_spec"
      | _ => false
    | .error _ => false

end WhyNotComplete

private def previewKeyValue? (key? : Option Informal.PreviewKey) : Option String :=
  key?.map (·.value)

private def relatedPreviewKeys (entries : Array RelatedEntry) : Array (String × Option String) :=
  entries.map fun entry =>
    (Informal.PreviewManifest.labelString entry.label, previewKeyValue? entry.previewKey)

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let text := VersoBlueprint.Vbp.Main.helpText
    text.contains "lake exe vbp query [--site <dir>] <selector>" &&
      text.contains "Query selectors:" &&
      text.contains "selectors" &&
      text.contains "node <label>" &&
      !text.contains "all <label>" &&
      text.contains "search <text>" &&
      text.contains "lake exe vbp build [--output <dir>] [--pdf] [--verbose]" &&
      text.contains "--pdf builds _out/site/pdf/main.pdf" &&
      text.contains "--verbose shows Blueprint generation phase progress during build" &&
      text.contains "--serve --port <n>" &&
      text.contains "build writes _out/site" &&
      !text.contains "lake exe vbp query [--site <dir>] node <label>"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let text := VersoBlueprint.Vbp.Main.buildHelpText
    text.contains "lake exe vbp build [--output <dir>] [--pdf] [--verbose]" &&
      text.contains "--verbose" &&
      text.contains "Show Blueprint generation phase progress" &&
      text.contains "--port <n>"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    (VersoBlueprint.Vbp.Main.conventionalGeneratorFiles "ProjectTemplate").map (·.toString) ==
        #["ProjectTemplateMain.lean", "Main.lean", "BlueprintMain.lean"] &&
      VersoBlueprint.Vbp.Main.generatorModuleFromFile (System.FilePath.mk "ProjectTemplateMain.lean") ==
        "ProjectTemplateMain" &&
      VersoBlueprint.Vbp.Main.generatorModuleFromFile
          (System.FilePath.mk "Blueprint" / "Main.lean") ==
        "Blueprint.Main"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.Main.generatorLeanArgs
        "ProjectTemplateMain.lean" "_out/site" false ==
      #["--run", "ProjectTemplateMain.lean", "--output", "_out/site"] &&
    VersoBlueprint.Vbp.Main.generatorLeanArgs
        "ProjectTemplateMain.lean" "_out/site" true ==
      #["--run", "ProjectTemplateMain.lean", "--output", "_out/site", "--verbose"]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let text := Informal.PreviewManifest.helpText
    text.contains "Blueprint PDF options:" &&
      text.contains "--pdf" &&
      text.contains "--pdf-engine <cmd>" &&
      text.contains "--pdf-runs <n>"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match Informal.PreviewManifest.parsePdfOptions
        ["--output", "_out/custom", "--pdf", "--pdf-engine", "xelatex", "--pdf-runs", "3", "--verbose"] with
    | .ok (opts, rest) =>
        opts.enabled &&
          opts.engine == "xelatex" &&
          opts.runs == 3 &&
          rest == ["--output", "_out/custom", "--verbose"]
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match Informal.PreviewManifest.parsePdfOptions ["--pdf-runs", "0"] with
    | .ok _ => false
    | .error err => err.contains "expected a positive integer"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    sampleManifest.frontier.actionableStageMap.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match
      sampleExternalManifest.findPrimaryQueryableEntry? "external_bodyless",
      sampleManifest.findPrimaryQueryableEntry? "addition_assoc" with
    | some externalEntry, some blockEntry =>
        sampleManifest.blockStatementEntries.size == 2 &&
          sampleExternalManifest.nodeEntries.size == 3 &&
          (sampleManifest.findPrimaryBlockEntry? "addition_assoc").map (·.key) ==
            some "informal:addition_assoc:statement" &&
          externalEntry.key ==
            Informal.PreviewManifest.externalMarkupEntryKey (label "external_bodyless") &&
          externalEntry.isQueryableStatement &&
          !externalEntry.requiresRenderedBody &&
          blockEntry.requiresRenderedBody &&
          sampleMetadataManifest.ownerValues == #["Alpha", "Zed"] &&
          sampleMetadataManifest.tagValues == #["alpha", "beta", "zeta"] &&
          ((sampleMetadataManifest.nodes.filterMap sampleMetadataManifest.index.nodeMetadata?).filter
            (·.hasTriageMetadata)).map (·.authoredLabel) ==
            #["zeta_statement", "alpha_statement"]
    | _, _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let node := label "ranked"
    let statement := finishNative node `statement
    let implementation := finishNative node `implementation
    let proof := finishNative node `proof
    let unknown := finishNative node (Name.mkSimple "unknown")
    let stage (actions : Array Informal.Frontier.ActionRow) :=
      ({ actions } : Informal.Frontier.Snapshot).actionableStageMap.get? node
    stage #[unknown] == none &&
      stage #[proof, implementation] == some "implementation" &&
      stage #[proof, implementation, statement] == some "statement" &&
      stage #[statement, implementation, proof] == some "statement"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let fixture := sampleMetadataManifest
    let duplicate := { fixture.previews[0]! with key := "external:zeta", targetKind := .externalMarkup }
    let duplicateResource := withNodeRows { fixture with previews := fixture.previews.push duplicate } metadataAssessment
    let queue (file : ManifestFile) := (executeQuery file ["work-queue"]).toOption
    let entries := queue fixture >>= (jsonArrayField? · "entries")
    let count := (executeQuery fixture ["stats"]).toOption >>= (jsonNatField? · "actionableCount")
    queue fixture == queue duplicateResource &&
      duplicateResource.nodeEntries.size == fixture.nodeEntries.size &&
      entries.any (fun rows => rows.size == 2) && count == some 2

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let artifacts := persistedFiles sampleUnfinalizedReferenceManifest sampleUnfinalizedReferenceCache
    let index := Informal.PreviewManifest.PreviewArtifactIndex.ofPersistedFiles artifacts
    let finalized := artifacts.manifest.finalizePreviewReferences index
    match finalized.findEntry? "informal:reference_source:statement" with
    | some source =>
        let expectedRelatedKeys := #[
          ("valid_target", some "informal:valid_target:statement"),
          ("cache_only_target", none),
          ("missing_cache_target", none)
        ]
        let groupKeys :=
          match finalized.groupForEntry? source with
          | some group => relatedPreviewKeys group.entries
          | none => #[]
        source.leanCodePreviewKeys == #["lean:Valid"] &&
          relatedPreviewKeys source.uses == expectedRelatedKeys &&
          relatedPreviewKeys source.usedBy == expectedRelatedKeys &&
          groupKeys == expectedRelatedKeys
    | none => false

-- Serialized cache availability and audits agree with the browser's blank-body
-- contract, including Unicode whitespace. Unreferenced invalid entries also fail.
#eval show IO Unit from do
  let target := "informal:valid_target:statement"
  let whitespace := #[0x0009, 0x000A, 0x000B, 0x000C, 0x000D, 0x0020, 0x00A0,
    0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007,
    0x2008, 0x2009, 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF]
  let blankBodies := #["", " \t\r\n"] ++ whitespace.map (fun code => String.singleton (Char.ofNat code))
  for body in blankBodies do
    let cache : HtmlCacheFile := { sampleUnfinalizedReferenceCache with
      entries := sampleUnfinalizedReferenceCache.entries.map fun entry =>
        if entry.key == target then { entry with html? := some body } else entry }
    let artifacts := persistedFiles sampleUnfinalizedReferenceManifest cache
    let index := Informal.PreviewManifest.PreviewArtifactIndex.ofPersistedFiles artifacts
    unless !index.resolves target do
      throw <| IO.userError "Blank cache body remained available"
    let errors := VersoBlueprint.Vbp.checkGeneratedData artifacts
    unless errors.contains s!"empty HTML cache body for key {target}" do
      throw <| IO.userError "Audit accepted a blank cache body"
    let finalized := artifacts.manifest.finalizePreviewReferences index
    let some source := finalized.findEntry? "informal:reference_source:statement"
      | throw <| IO.userError "Reference filtering removed semantic source data"
    unless source.uses.all (fun entry => entry.previewKey.map (·.value) != some target) do
      throw <| IO.userError "Reference filtering retained a blank body's preview key"
  let orphan := persistedFiles {} { entries := #[{ key := "orphan", html? := some " " }] }
  unless (VersoBlueprint.Vbp.checkGeneratedData orphan).contains
      "empty HTML cache body for key orphan" do
    throw <| IO.userError "Audit ignored an unreferenced blank cache body"
  for body in #["<span></span>", " body ", String.singleton (Char.ofNat 0x200B)] do
    let artifacts := persistedFiles sampleUnfinalizedReferenceManifest
      { entries := #[{ key := target, html? := some body }] }
    unless (Informal.PreviewManifest.PreviewArtifactIndex.ofPersistedFiles artifacts).resolves target do
      throw <| IO.userError "Blank-body check rejected a nonblank fragment"

private partial def freshVbpFixtureRoot : IO System.FilePath := do
  let suffix ← IO.rand 0 1000000000000
  let root :=
    System.FilePath.mk ".lake" / "build" / "tmp" /
      "verso-blueprint-vbp-test" / toString suffix
  if ← root.pathExists then
    freshVbpFixtureRoot
  else
    pure root

private def writeManifestOnlySite (site : System.FilePath) : IO Unit := do
  let dataDir := site / "html-multi" / "-verso-data"
  IO.FS.createDirAll dataDir
  IO.FS.writeFile
    (dataDir / Informal.PreviewManifest.manifestFilename)
    (toJson sampleManifest).compress

private def writeRawManifestOnlySite (site : System.FilePath) (manifestJson : Json) : IO Unit := do
  let dataDir := site / "html-multi" / "-verso-data"
  IO.FS.createDirAll dataDir
  IO.FS.writeFile
    (dataDir / Informal.PreviewManifest.manifestFilename)
    manifestJson.compress

private def queryExamples : List (String × List String) := [
  ("selectors", ["selectors"]),
  ("labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]", ["labels"]),
  ("node <label>", ["node", "addition_assoc"]),
  ("node-compact <label>", ["node-compact", "addition_assoc"]),
  ("status <label>", ["status", "addition_assoc"]),
  ("frontier <label> [--full]", ["frontier", "addition_assoc"]),
  ("outstanding [--offset <n>] [--limit <n>]", ["outstanding", "--limit", "3", "--offset", "0"]),
  ("realizations <label>", ["realizations", "addition_assoc"]),
  ("why-not-complete <label>", ["why-not-complete", "addition_assoc"]),
  ("uses <label>", ["uses", "addition_assoc"]),
  ("used-by <label>", ["used-by", "addition_assoc"]),
  ("group <label>", ["group", "addition_assoc"]),
  ("owners", ["owners"]),
  ("tags", ["tags"]),
  ("work-queue", ["work-queue"]),
  ("prose-backlog [--ready-only] [--full]", ["prose-backlog"]),
  ("diagnostics [--full]", ["diagnostics"]),
  ("metadata", ["metadata"]),
  ("search <text>", ["search", "addition"]),
  ("code <decl>", ["code", "Nat.add"]),
  ("stats", ["stats"])
]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    queryExamples.map (·.1) ==
        VersoBlueprint.Vbp.querySelectorLines &&
      (queryExamples.all fun (_, args) =>
        match VersoBlueprint.Vbp.parseQueryPlan args with
        | .ok none => args == ["selectors"]
        | .ok (some _) => args != ["selectors"]
        | .error _ => false) &&
      (match VersoBlueprint.Vbp.parseQueryPlan ["future-selector"] with
       | .error err => err == "unknown query selector 'future-selector'"
       | .ok _ => false) &&
      (match VersoBlueprint.Vbp.parseQueryPlan ["node"] with
       | .error err =>
           err == "invalid arguments for query selector 'node'; expected 'node <label>'"
       | .ok _ => false)

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let json := toJson sampleManifest
    match
      jsonNatField? json Informal.PreviewManifest.manifestInternalSchemaVersionField,
      jsonArrayField? json "previews",
      jsonArrayField? json "groups" with
    | some version, some previews, some groups =>
        version == Informal.PreviewManifest.manifestInternalSchemaVersion &&
          previews.foldl
            (fun ok entry =>
              ok && (jsonField? entry "sourceLocation").isSome &&
                (jsonField? entry "group").isNone)
            true &&
          groups == sampleManifest.groups.map toJson
    | _, _, _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["selectors"] with
    | .ok json =>
        match jsonArrayField? json "selectors" with
        | some selectors =>
            jsonHasApiStability json &&
              jsonArrayContainsString selectors "selectors" &&
              jsonArrayContainsString selectors "node <label>" &&
              !jsonArrayContainsString selectors "all <label>" &&
              jsonArrayContainsString selectors "work-queue" &&
              jsonArrayContainsString selectors "metadata" &&
              jsonArrayContainsString selectors "search <text>"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleMetadataManifest ["work-queue"] with
    | .ok json =>
        match jsonArrayField? json "entries" with
        | some entries =>
            match
              entries.find? (fun entry => jsonStringField? entry "label" == some "zeta_statement"),
              entries.find? (fun entry => jsonStringField? entry "label" == some "proof_statement") with
            | some statementEntry, some proofEntry =>
                entries.size == 2 &&
                  jsonHasApiStability json &&
                  jsonStringField? statementEntry "nextStep" == some "statement" &&
                  jsonStringField? statementEntry "statementStatus" == some "ready to formalize" &&
                  jsonStringField? statementEntry "proofStatus" == some "no proof status" &&
                  (jsonField? statementEntry "key").isNone &&
                  (jsonField? statementEntry "href").isNone &&
                  (jsonField? statementEntry "leanCodePreviewKeys").isNone &&
                  jsonStringField? proofEntry "nextStep" == some "proof" &&
                  jsonStringField? proofEntry "statementStatus" == some "formalized" &&
                  jsonStringField? proofEntry "proofStatus" == some "Lean code incomplete" &&
                  (jsonField? proofEntry "owner").isNone &&
                  (jsonField? proofEntry "tags").isNone
            | _, _ => false
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleMetadataManifest ["metadata"] with
    | .ok json =>
        match jsonArrayField? json "entries" with
        | some entries =>
            entries.size == 2 &&
              jsonArrayHasStringField entries "label" "zeta_statement" &&
              jsonArrayHasStringField entries "label" "alpha_statement"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["labels"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            let spec? := labels.find? (fun e => jsonStringField? e "label" == some "addition_spec")
            let assoc? := labels.find? (fun e => jsonStringField? e "label" == some "addition_assoc")
            jsonHasApiStability json &&
              spec?.any (fun e =>
                (jsonField? e "authoredLabel").isNone &&
                (jsonField? e "key").isNone &&
                (jsonField? e "href").isNone &&
                (jsonField? e "leanCodePreviewKeys").isNone &&
                (jsonField? e "priority").isNone) &&
              assoc?.any (fun e =>
                (jsonField? e "authoredLabel").isNone &&
                jsonStringField? e "ownerDisplayName" == some "Project Author" &&
                (jsonArrayField? e "tags").any (·.size > 0) &&
                (jsonField? e "leanCodePreviewKeys").isNone) &&
              !jsonArrayHasStringField labels "label" "Nat.add_assoc"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleExternalManifest ["labels"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            let ext? := labels.find? (fun e => jsonStringField? e "label" == some "external_bodyless")
            jsonHasApiStability json &&
              ext?.any (fun e =>
                (jsonField? e "authoredLabel").isNone &&
                jsonStringField? e "ownerDisplayName" == some "Source Author" &&
                (jsonField? e "href").isNone &&
                (jsonField? e "prUrl").isNone) &&
              !jsonArrayHasStringField labels "label" "Nat.add_assoc"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let manifest : ManifestFile := withNodeRows {
      previews := #[{
        key := "informal:alias_proof:proof"
        targetKind := .block
        label := label "alias_proof"
        authoredLabel := "Alias Proof"
        facet := .proof
        kind := some .lemma
        title := "Alias Proof"
        href := some "sect0001.html#alias_proof"
      }]
    }
    match executeQuery manifest ["labels"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some #[entry] =>
            jsonStringField? entry "label" == some "alias_proof" &&
              jsonStringField? entry "authoredLabel" == some "Alias Proof" &&
              jsonStringField? entry "facet" == some "proof" &&
              jsonStringField? entry "kind" == some "lemma" &&
              (jsonField? entry "key").isNone &&
              (jsonField? entry "href").isNone &&
              (jsonField? entry "leanCodePreviewKeys").isNone
        | _ => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["node", "addition_assoc"] with
    | .ok json =>
        match jsonArrayField? json "statementUses" with
        | some statementUses =>
            jsonHasApiStability json &&
              jsonStringField? json "label" == some "addition_assoc" &&
              jsonStringField? json "authoredLabel" == some "addition_assoc" &&
              jsonStringField? json "ownerDisplayName" == some "Project Author" &&
              jsonArrayHasStringField statementUses "label" "addition_spec" &&
              jsonArrayContainsString (jsonArrayField? json "leanCodePreviewKeys" |>.getD #[]) "lean:Nat.add_assoc"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleExternalManifest ["node", "external_bodyless"] with
    | .ok json =>
        match jsonArrayField? json "statementUses" with
        | some statementUses =>
            jsonHasApiStability json &&
              jsonStringField? json "targetKind" == some "externalMarkup" &&
              jsonStringField? json "label" == some "external_bodyless" &&
              jsonStringField? json "ownerDisplayName" == some "Source Author" &&
              jsonArrayHasStringField statementUses "label" "addition_spec"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["used-by", "addition_spec"] with
    | .ok json =>
        match jsonArrayField? json "usedBy" with
        | some usedBy =>
            jsonHasApiStability json &&
              jsonStringField? json "label" == some "addition_spec" &&
              jsonArrayHasStringField usedBy "label" "addition_assoc" &&
              jsonArrayHasStringField usedBy "previewKey" "informal:addition_assoc:statement"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleEmptyRelationManifest ["uses", "relation_source"] with
    | .ok json =>
        match jsonArrayField? json "uses" with
        | some uses =>
            jsonHasApiStability json &&
              jsonArrayHasStringField uses "label" "relation_target" &&
              jsonArrayHasNullField uses "previewKey" &&
              !jsonArrayHasStringField uses "previewKey" ""
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["all", "addition_assoc"] with
    | .ok _ => false
    | .error err => err == "unknown query selector 'all'"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["search", "assoc"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            jsonStringField? json "query" == some "assoc" &&
              jsonArrayHasStringField labels "label" "addition_assoc" &&
              !jsonArrayHasStringField labels "label" "addition_spec"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["search", "THEOREM"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            jsonStringField? json "query" == some "THEOREM" &&
              jsonArrayHasStringField labels "label" "addition_assoc" &&
              !jsonArrayHasStringField labels "label" "addition_spec"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["code", "Nat.add_assoc"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            jsonStringField? json "query" == some "Nat.add_assoc" &&
              jsonArrayHasStringField labels "label" "addition_assoc"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleExternalManifest ["code", "Nat.mul_assoc"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            jsonStringField? json "query" == some "Nat.mul_assoc" &&
              jsonArrayHasStringField labels "label" "external_bodyless"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleInlineCodeManifest ["code", "Inline.localDef"] with
    | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
            jsonStringField? json "query" == some "Inline.localDef" &&
              jsonArrayHasStringField labels "label" "inline_code_label"
        | none => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["stats"] with
    | .ok json =>
        match jsonField? json "byKind", jsonField? json "byTag" with
        | some byKind, some byTag =>
            jsonHasApiStability json &&
              jsonNatField? json "statements" == some 2 &&
              jsonNatField? byKind "definition" == some 1 &&
              jsonNatField? byKind "theorem" == some 1 &&
              jsonNatField? byTag "starter" == some 2
        | _, _ => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleExternalManifest ["stats"] with
    | .ok json =>
        match jsonField? json "byKind", jsonField? json "byTag" with
        | some byKind, some byTag =>
            jsonHasApiStability json &&
              jsonNatField? json "statements" == some 3 &&
              jsonNatField? byKind "corollary" == some 1 &&
              jsonNatField? byTag "external-source" == some 1
        | _, _ => false
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest [] with
    | .ok _ => false
    | .error err => err == "missing query selector"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["bogus"] with
    | .ok _ => false
    | .error err => err == "unknown query selector 'bogus'"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match executeQuery sampleManifest ["node", "missing_label"] with
    | .ok json =>
        jsonHasApiStability json &&
          jsonStringField? json "error" == some "unknown-label" &&
          jsonStringField? json "label" == some "missing_label"
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.checkGeneratedData (persistedFiles sampleManifest sampleCache) |>.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.checkGeneratedData
      (persistedFiles sampleGroupManifest sampleGroupCache) |>.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.checkGeneratedData
      (persistedFiles sampleExternalGroupManifest sampleExternalGroupCache) |>.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let orphanedManifest := { sampleGroupManifest with groups := #[] }
    let group := sampleGroupManifest.groups[0]!
    let duplicateGroupManifest := {
      sampleGroupManifest with groups := sampleGroupManifest.groups.push group
    }
    let firstMember := group.entries[0]!
    let duplicateMemberManifest := {
      sampleGroupManifest with
        groups := #[{ group with entries := group.entries.push firstMember }]
    }
    let secondGroup := {
      group with
        label := label "second_group"
        title := "Second group"
        entries := #[firstMember]
    }
    let crossGroupMemberManifest := {
      sampleGroupManifest with groups := sampleGroupManifest.groups.push secondGroup
    }
    let missingMemberManifest := {
      sampleGroupManifest with
        groups := #[{
          group with entries := group.entries.filter (·.label != label "group_member")
        }]
    }
    let omittedPeerManifest := {
      sampleGroupManifest with
        previews := sampleGroupManifest.previews.filter (·.label != label "group_peer")
        nodes := sampleGroupManifest.nodes.filter (·.label != label "group_peer")
    }
    let orphanMemberManifest := { omittedPeerManifest with
      groups := #[{ group with entries := group.entries.map fun member =>
        if member.label == label "group_peer" then
          { member with previewKey := Informal.PreviewKey.ofString? "informal:group_peer:statement" }
        else member }] }
    let mismatchedParentManifest := {
      sampleGroupManifest with
        previews := sampleGroupManifest.previews.map fun entry =>
          if entry.label == label "group_member" then
            { entry with parent := some (label "second_group"), parentTitle := some "Second group" }
          else
            entry
        groups := sampleGroupManifest.groups.push { secondGroup with entries := #[] }
    }
    let mismatchedTitleManifest := {
      sampleGroupManifest with
        previews := sampleGroupManifest.previews.map fun entry =>
          if entry.label == label "group_member" then
            { entry with parentTitle := some "Stale group title" }
          else
            entry
    }
    let unparentedMemberManifest := {
      sampleGroupManifest with
        previews := sampleGroupManifest.previews.map fun entry =>
          if entry.label == label "group_member" then
            { entry with parent := none, parentTitle := none }
          else
            entry
    }
    let emptyGroupLabelManifest := {
      sampleGroupManifest with groups := #[{ group with label := .anonymous }]
    }
    let emptyGroupTitleManifest := {
      sampleGroupManifest with groups := #[{ group with title := "  " }]
    }
    let emptyMemberLabelManifest := {
      sampleGroupManifest with
        groups := #[{
          group with
            entries := group.entries.map fun member =>
              if member.label == firstMember.label then
                { member with label := .anonymous }
              else
                member
        }]
    }
    let emptyEntryLabelManifest := {
      sampleGroupManifest with
        previews := sampleGroupManifest.previews.map fun entry =>
          if entry.label == label "group_member" then
            { entry with label := .anonymous }
          else
            entry
    }
    let invalidParentManifest := {
      sampleGroupManifest with
        previews := sampleGroupManifest.previews.map fun entry =>
          if entry.label == label "group_member" then
            { entry with parent := some .anonymous }
          else
            entry
    }
    let checkGroups manifest :=
      VersoBlueprint.Vbp.checkGeneratedData (persistedFiles manifest sampleGroupCache)
    let orphanErrors := checkGroups orphanedManifest
    let duplicateGroupErrors := checkGroups duplicateGroupManifest
    let duplicateMemberErrors := checkGroups duplicateMemberManifest
    let crossGroupMemberErrors := checkGroups crossGroupMemberManifest
    let missingMemberErrors := checkGroups missingMemberManifest
    let bodylessCache : HtmlCacheFile := { sampleGroupCache with
      entries := sampleGroupCache.entries.filter (·.key != "informal:group_peer:statement") }
    let omittedPeerErrors := VersoBlueprint.Vbp.checkGeneratedData
      (persistedFiles omittedPeerManifest bodylessCache)
    let orphanMemberErrors := checkGroups orphanMemberManifest
    let mismatchedParentErrors := checkGroups mismatchedParentManifest
    let mismatchedTitleErrors := checkGroups mismatchedTitleManifest
    let unparentedMemberErrors := checkGroups unparentedMemberManifest
    let emptyGroupLabelErrors := checkGroups emptyGroupLabelManifest
    let emptyGroupTitleErrors := checkGroups emptyGroupTitleManifest
    let emptyMemberLabelErrors := checkGroups emptyMemberLabelManifest
    let emptyEntryLabelErrors := checkGroups emptyEntryLabelManifest
    let invalidParentErrors := checkGroups invalidParentManifest
    omittedPeerErrors.contains "manifest group sample_group member group_peer has no matching manifest entry" &&
      orphanErrors.any (fun err =>
      err == "entry informal:group_member:statement references missing manifest group: sample_group") &&
      duplicateGroupErrors.any (fun err =>
        err == "duplicate manifest group label: sample_group") &&
      duplicateMemberErrors.any (fun err =>
        err == "duplicate member group_member in manifest group sample_group") &&
      crossGroupMemberErrors.any (fun err =>
        err ==
          "manifest member group_member belongs to multiple groups: sample_group and second_group") &&
      missingMemberErrors.any (fun err =>
        err == "entry informal:group_member:statement is missing from manifest group: sample_group") &&
      orphanMemberErrors.any (fun err =>
        err == "manifest group sample_group member group_peer has no matching manifest entry") &&
      mismatchedParentErrors.any (fun err =>
        err ==
          "entry informal:group_member:statement belongs to manifest group sample_group but references second_group") &&
      mismatchedTitleErrors.any (fun err =>
        err ==
          "entry informal:group_member:statement has inconsistent parentTitle for manifest group: sample_group") &&
      unparentedMemberErrors.any (fun err =>
        err ==
          "entry informal:group_member:statement has no parent but is listed in manifest group: sample_group") &&
      emptyGroupLabelErrors.any (· == "manifest group has empty label") &&
      emptyGroupTitleErrors.any (· == "manifest group sample_group has empty title") &&
      emptyMemberLabelErrors.any (· == "manifest group sample_group has member with empty label") &&
      emptyEntryLabelErrors.any (· == "entry informal:group_member:statement is missing label") &&
      invalidParentErrors.any (· == "entry informal:group_member:statement has invalid parent")

/- Bodyless rows have the same parent and group membership checks as facets. -/
/-- info: true -/
#guard_msgs in
#eval show Bool from Id.run do
  let some peer := sampleGroupManifest.previews.find? (·.label == label "group_peer") | return false
  let some group := sampleGroupManifest.groups[0]? | return false
  let bodyless := peer.nodeMetadata
  let manifest := { sampleGroupManifest with
    previews := sampleGroupManifest.previews.filter (·.key != peer.key) }
  let cache := { sampleGroupCache with entries := sampleGroupCache.entries.filter (·.key != peer.key) }
  let check (manifest : ManifestFile) (node : Informal.PreviewManifest.NodeOccurrenceMetadata) :=
    let manifest := { manifest with nodes := manifest.nodes.map fun row =>
      if row.label == node.label then { row with primaryKey := none, bodyless := some node } else row }
    VersoBlueprint.Vbp.checkGeneratedData (persistedFiles manifest cache)
  let missingMember := { manifest with
    groups := #[{ group with entries := group.entries.filter (·.label != peer.label) }] }
  return (check manifest bodyless).isEmpty &&
    (check manifest { bodyless with parent := none }).contains
      "bodyless node group_peer has parentTitle without parent" &&
    (check manifest { bodyless with parent := none }).contains
      "bodyless node group_peer has no parent but is listed in manifest group: sample_group" &&
    (check manifest { bodyless with parentTitle := some "Stale group" }).contains
      "bodyless node group_peer has inconsistent parentTitle for manifest group: sample_group" &&
    (check { manifest with groups := #[] } bodyless).contains
      "bodyless node group_peer references missing manifest group: sample_group" &&
    (check missingMember bodyless).contains "bodyless node group_peer is missing from manifest group: sample_group"

/- A code-only group needs a panel for publication, but never a parent fragment. -/
/-- info: true -/
#guard_msgs in
#eval
  let key := "informal:code_shell:statement"
  let entry : Informal.PreviewManifest.Entry := {
    key, targetKind := .block, label := label "code_shell", facet := .statement
    title := "Code shell", codeOnlyPreview := true }
  let member := { entry with key := "member", targetKind := .leanDecl, codeOnlyPreview := false }
  let panel : Informal.PreviewManifest.HtmlCache.Entry := { key := member.key, html? := some "<pre>x</pre>" }
  let check (keys : Array String) (extra : Array Informal.PreviewManifest.HtmlCache.Entry := #[]) :=
    VersoBlueprint.Vbp.checkGeneratedData <| persistedFiles
      (withNodeRows { previews := #[{ entry with leanCodePreviewKeys := keys }, member] })
      { entries := #[panel] ++ extra }
  (check #[]).isEmpty &&
    check #[key] == #[s!"self-referential Lean preview key on {key}"] &&
    (check #[member.key]).isEmpty &&
    (check #[member.key] #[{ key, codeOverrides? := some #[(member.key, "override")] }]).isEmpty &&
    (check #[member.key] #[{ key, html? := some "<span></span>" }]).contains
      s!"code-only preview {key} also has an HTML cache body"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.checkGeneratedData
      (persistedFiles sampleEmptyRelationManifest sampleEmptyRelationCache) |>.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.checkGeneratedData
      (persistedFiles sampleSemanticOnlyExternalManifest sampleSemanticOnlyExternalCache) |>.isEmpty

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let errors := VersoBlueprint.Vbp.checkGeneratedData <|
      persistedFiles sampleCacheOnlyRelationManifest sampleCacheOnlyRelationCache
    errors.any (fun err =>
      err.contains "missing manifest entry for uses of informal:relation_source:statement relation cache_only_relation" &&
        err.contains "informal:cache_only_relation:statement") &&
      !errors.any (fun err =>
        err.contains "missing preview body" &&
          err.contains "informal:cache_only_relation:statement")

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let entry := sampleManifest.previews[0]!
    let cacheEntry := sampleCache.entries[0]!
    -- Even byte-identical duplicates violate the unique-key artifact contract.
    let manifestCopies := #[entry, { entry with title := "conflicting title" }]
    let cacheCopies := #[cacheEntry, { cacheEntry with html? := some "<p>conflicting body</p>" }]
    manifestCopies.all (fun copy =>
      VersoBlueprint.Vbp.checkGeneratedData (persistedFiles
        { sampleManifest with previews := sampleManifest.previews.push copy } sampleCache) ==
          #[s!"duplicate manifest preview key: {entry.key}"]) &&
    cacheCopies.all (fun copy =>
      VersoBlueprint.Vbp.checkGeneratedData (persistedFiles sampleManifest
        { sampleCache with entries := sampleCache.entries.push copy }) ==
          #[s!"duplicate HTML cache key: {cacheEntry.key}"])

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let entry := sampleManifest.previews[0]!
    let cacheEntry := sampleCache.entries[0]!
    let errors := VersoBlueprint.Vbp.checkGeneratedData (persistedFiles
      { sampleManifest with previews := sampleManifest.previews.push entry }
      { sampleCache with entries := sampleCache.entries.push { cacheEntry with html? := some " " } })
    errors.contains s!"duplicate manifest preview key: {entry.key}" &&
      errors.contains s!"duplicate HTML cache key: {cacheEntry.key}" &&
      errors.contains s!"empty HTML cache body for key {cacheEntry.key}"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let json := VersoBlueprint.Vbp.checkJson (persistedFiles sampleManifest sampleCache)
    jsonHasApiStability json &&
      jsonBoolField? json "ok" == some true &&
      jsonNatField? json "manifestEntries" == some 3 &&
      jsonNatField? json "htmlCacheEntries" == some 3

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let json := VersoBlueprint.Vbp.checkJsonFromErrors
      (persistedFiles sampleManifest sampleCache) #["forced diagnostic"]
    let errors := jsonArrayField? json "errors" |>.getD #[]
    jsonBoolField? json "ok" == some false &&
      jsonArrayContainsString errors "forced diagnostic"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let brokenCache : HtmlCacheFile := {
      entries := sampleCache.entries.filter (fun entry => entry.key != "lean:Nat.add_assoc")
    }
    VersoBlueprint.Vbp.checkGeneratedData (persistedFiles sampleManifest brokenCache)
      |>.any (·.contains "lean:Nat.add_assoc")

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  writeManifestOnlySite site
  let manifest ← VersoBlueprint.Vbp.readManifestForSite site
  let queryOk :=
    match executeQuery manifest ["labels"] with
    | .ok json =>
        let labels := jsonArrayField? json "labels" |>.getD #[]
        jsonArrayHasStringField labels "label" "addition_assoc"
    | .error _ => false
  let cacheMissing ←
    try
      let _ ← VersoBlueprint.Vbp.readHtmlCacheForSite site
      pure false
    catch err =>
      let message := IO.Error.toString err
      pure <| message.contains "run `lake exe vbp build` first" &&
        !message.contains "vbp check"
  pure (queryOk && cacheMissing)

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  let staleManifestJson := Json.mkObj [
    ("previews", Json.arr #[]),
    ("sourceDocuments", Json.arr #[])
  ]
  writeRawManifestOnlySite site staleManifestJson
  try
    let _ ← VersoBlueprint.Vbp.readManifestForSite site
    pure false
  catch err =>
    let message := IO.Error.toString err
    pure <|
      message.contains "unsupported internal Blueprint manifest schema" &&
        message.contains Informal.PreviewManifest.manifestInternalSchemaVersionField &&
        message.contains "lake exe vbp build"

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  let staleManifestJson := Json.mkObj [
    (Informal.PreviewManifest.manifestInternalSchemaVersionField,
      toJson (Informal.PreviewManifest.manifestInternalSchemaVersion - 1)),
    ("previews", Json.arr #[]),
    ("groups", Json.arr #[]),
    ("sourceDocuments", Json.arr #[])
  ]
  writeRawManifestOnlySite site staleManifestJson
  try
    let _ ← VersoBlueprint.Vbp.readManifestForSite site
    pure false
  catch err =>
    let message := IO.Error.toString err
    pure <|
      message.contains "unsupported internal Blueprint manifest schema" &&
        message.contains "found" &&
        message.contains "expected" &&
        message.contains "lake exe vbp build"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--output", "_out/custom", "--serve", "--port", "8080"] {} with
    | .ok opts =>
        opts.output.toString == "_out/custom" &&
          opts.serve &&
          opts.port? == some 8080
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--port", "not-a-port"] {} with
    | .ok _ => false
    | .error err => err.contains "invalid --port value"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--port", "8080"] {} with
    | .ok _ => false
    | .error err => err == "--port requires --serve"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--port", "8080", "--serve"] {} with
    | .ok opts =>
        opts.serve &&
          opts.port? == some 8080
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions
        ["--output", "_out/custom", "--pdf", "--pdf-engine", "xelatex", "--pdf-runs", "3",
          "--verbose"] {} with
    | .ok opts =>
        opts.output.toString == "_out/custom" &&
          opts.pdf &&
          opts.pdfEngine? == some "xelatex" &&
          opts.pdfRuns? == some 3 &&
          opts.verbose
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--port", "70000"] {} with
    | .ok _ => false
    | .error err =>
        err.contains "invalid --port value" &&
          err.contains "65535"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--output"] {} with
    | .ok _ => false
    | .error err => err == "missing value after --output"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--bogus"] {} with
    | .ok _ => false
    | .error err => err == "unknown build option '--bogus'"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions
        ["--output", "_out/custom", "--rosetta-bundle", "analysis.json"] {} with
    | .ok opts =>
        opts.output.toString == "_out/custom" &&
          opts.rosettaBundle?.map System.FilePath.toString == some "analysis.json"
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--rosetta-bundle"] {} with
    | .ok _ => false
    | .error err => err.contains "Missing filename"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions ["--rosetta-bundle", ""] {} with
    | .ok _ => false
    | .error err => err == "empty path after --rosetta-bundle"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseBuildOptions
        ["--rosetta-bundle", "a.json", "--rosetta-bundle", "b.json"] {} with
    | .ok _ => false
    | .error err => err == "--rosetta-bundle may only be given once"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match Informal.PreviewManifest.parseRosettaReplayOptions
        ["--rosetta-bundle", "a.json", "--rosetta-source-dir", "src", "--rosetta-source-dir", "manual",
         "--rosetta-package-src-dir", "MyPkg=/tmp/a=b/pkg", "--verbose"] with
    | .ok (opts, rest) =>
        opts.bundle?.map System.FilePath.toString == some "a.json" &&
          opts.sourceDirs.map System.FilePath.toString == #["src", "manual"] &&
          opts.packageSrcDirs == #[("MyPkg", System.FilePath.mk "/tmp/a=b/pkg")] &&
          rest == ["--verbose"]
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let target : Informal.RosettaReplay.PackageSourceTarget := {
      packageId := "MyPkg", dir := "/tmp/manual", modulePrefixes := #[`MyPkg]
    }
    let expected :=
      "--rosetta-source-dir, --rosetta-package-src-dir, and --rosetta-package-target require --rosetta-bundle"
    (match Informal.PreviewManifest.parseRosettaReplayOptions ["--rosetta-source-dir", "src"] with
     | .error err => err == expected
     | .ok _ => false) &&
    (match Informal.PreviewManifest.parseRosettaReplayOptions
        ["--rosetta-package-target", (Lean.toJson target).compress] with
     | .error err => err == expected
     | .ok _ => false)

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match Informal.PreviewManifest.parseRosettaReplayOptions ["--rosetta-bundle", "a.json", "--rosetta-package-src-dir", "bad"] with
    | .ok _ => false
    | .error err => err.contains "expected '<package>=<dir>'"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let target : Informal.RosettaReplay.PackageSourceTarget := {
      packageId := "MyPkg", dir := "/tmp/manual", modulePrefixes := #[`MyPkg]
    }
    match Informal.PreviewManifest.parseRosettaReplayOptions
        ["--rosetta-bundle", "a.json", "--rosetta-package-target", (Lean.toJson target).compress] with
    | .ok (opts, rest) => opts.packageTargets == #[target] && rest.isEmpty
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseSiteOptions ["--site", "_out/custom", "node", "addition_assoc"] {} with
    | .ok opts =>
        opts.site.toString == "_out/custom" &&
          opts.rest == ["node", "addition_assoc"]
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseSiteOptions ["--site"] {} with
    | .ok _ => false
    | .error err => err.contains "missing value after --site"

/-- info: discover does not accept arguments
---
info: true -/
#guard_msgs in
#eval do
  let code ← VersoBlueprint.Vbp.Main.main ["discover", "extra"]
  pure (code == 2)

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let invalid := ["", "  ", "--serve", "-h"]
    invalid.all (fun path =>
      !(VersoBlueprint.Vbp.Main.parseBuildOptions ["--output", path] {}).isOk &&
      !(VersoBlueprint.Vbp.Main.parseSiteOptions ["--site", path] {}).isOk) &&
    ["./-site", " output with spaces "].all (fun path =>
      match VersoBlueprint.Vbp.Main.parseBuildOptions ["--output", path] {},
          VersoBlueprint.Vbp.Main.parseSiteOptions ["labels", "--site", path] {} with
      | .ok build, .ok query =>
          build.output.toString == path && query.site.toString == path && query.rest == ["labels"]
      | _, _ => false)

/-- info: unexpected check argument '--typo'; check accepts only --site <dir>
---
info: true -/
#guard_msgs in
#eval do
  -- No generated site is needed to reject malformed arguments.
  let site ← freshVbpFixtureRoot
  let code ← VersoBlueprint.Vbp.Main.main ["check", "--site", site.toString, "--typo"]
  pure (code == 2)

open Verso Genre Manual in
#docs (Manual) originalRouteDoc "Route audit" :=
:::::::
# Old Chapter

An original chapter.

## Old Section

A section under the original chapter.

# Removed Chapter

A chapter that is removed on rebuild.
:::::::

open Verso Genre Manual in
#docs (Manual) rebuiltRouteDoc "Route audit" :=
:::::::
# Renamed Chapter

The current chapter.
:::::::

-- Generate two revisions into the same output, then exercise the CLI on the
-- actual xrefs and pages. These chapters carry no Blueprint previews.
open Verso Genre Manual in
#eval show IO Unit from do
  let site ← freshVbpFixtureRoot
  let html := site / "html-multi"
  let config : Verso.Genre.Manual.RenderConfig := {
    destination := site, htmlDepth := 2, emitHtmlSingle := .no, features := {} }
  let generate text := Informal.PreviewManifest.blueprintMainWithPreviewData text []
    (by exact extension_impls%) (config := config)
  let (_, code) ← IO.FS.withIsolatedStreams <|
    generate originalRouteDoc.toPart
  unless code == 0 do throw <| IO.userError "Initial route fixture failed to render"
  let custom := html / "custom" / "index.html"
  IO.FS.createDirAll (html / "custom")
  let userHtml := "<!DOCTYPE html><html><title>Unmanaged page</title></html>"
  IO.FS.writeFile custom userHtml
  let embedded := html / "embedded" / "chapter" / "index.html"
  let embeddedHtml ← IO.FS.readFile (html / "Old-Chapter" / "index.html")
  IO.FS.createDirAll (html / "embedded" / "chapter")
  IO.FS.writeFile embedded embeddedHtml
  -- Cross-version rebuild controls: stock v4.35 (indented) and v4.36 (compact)
  -- manual pages at depth 1 must be reported stale, while copies at depth 2 must not.
  let legacyV435Html :=
    "<!DOCTYPE html>\n<html>\n  <head>\n    <script>\n      (function(){\n" ++
    "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;\n" ++
    "})();\n    </script>\n    <base href=\"./../\">\n    <title>Legacy v4.35</title>\n  </head>\n</html>\n"
  let legacyV435 := html / "Legacy-V435" / "index.html"
  IO.FS.createDirAll (html / "Legacy-V435")
  IO.FS.writeFile legacyV435 legacyV435Html
  let embeddedLegacyV435 := html / "embedded" / "legacy-v435" / "index.html"
  IO.FS.createDirAll (html / "embedded" / "legacy-v435")
  IO.FS.writeFile embeddedLegacyV435 legacyV435Html
  let legacyV436Html :=
    "<!DOCTYPE html>\n<html><head><script>(function(){\n" ++
    "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;\n" ++
    "})()</script><base href=\"./../\"/><title>Legacy v4.36</title></head></html>\n"
  let legacyV436 := html / "Legacy-V436" / "index.html"
  IO.FS.createDirAll (html / "Legacy-V436")
  IO.FS.writeFile legacyV436 legacyV436Html
  let embeddedLegacyV436 := html / "embedded" / "legacy-v436" / "index.html"
  IO.FS.createDirAll (html / "embedded" / "legacy-v436")
  IO.FS.writeFile embeddedLegacyV436 legacyV436Html
  let check := fun path => IO.FS.withIsolatedStreams <|
    VersoBlueprint.Vbp.Main.main ["check", "--site", path.toString]
  let (initial, code) ← check site
  let initialReports := Json.parse initial >>= (·.getObjValAs? (Array String) "errors")
  unless code == 1 && initialReports.toOption == some #[
      "stale generated HTML route: /Legacy-V435/",
      "stale generated HTML route: /Legacy-V436/"] do
    throw <| IO.userError s!"Initial cross-version route audit failed: {initial}"
  -- Remove the Build 1 receipt to verify `vbp check` still reports stale pages on legacy
  -- pre-receipt outputs when rebuilt without a prior committed receipt.
  IO.FS.removeFile (site / VersoBlueprint.Vbp.committedOwnedRoutesFilename)
  let (_, code) ← IO.FS.withIsolatedStreams <|
    generate rebuiltRouteDoc.toPart
  unless code == 0 && (← (html / "Renamed-Chapter" / "index.html").pathExists) do
    throw <| IO.userError "Renamed route fixture failed to render"
  for path in #[site, html] do
    let (result, code) ← check path
    let reports := Json.parse result >>= (·.getObjValAs? (Array String) "errors")
    unless code == 1 && reports.toOption == some #[
        "stale generated HTML route: /Legacy-V435/",
        "stale generated HTML route: /Legacy-V436/",
        "stale generated HTML route: /Old-Chapter/",
        "stale generated HTML route: /Old-Chapter/Old-Section/",
        "stale generated HTML route: /Removed-Chapter/"] do
      throw <| IO.userError s!"Wrong stale-route CLI result: {result}"
  unless (← IO.FS.readFile custom) == userHtml && (← IO.FS.readFile embedded) == embeddedHtml &&
      (← IO.FS.readFile legacyV435) == legacyV435Html &&
      (← IO.FS.readFile embeddedLegacyV435) == legacyV435Html &&
      (← IO.FS.readFile legacyV436) == legacyV436Html &&
      (← IO.FS.readFile embeddedLegacyV436) == legacyV436Html &&
      (← (html / "Old-Chapter" / "index.html").pathExists) &&
      (← (html / "Removed-Chapter" / "index.html").pathExists) do
    throw <| IO.userError "Route audit modified site content"
  -- Snapshot-diff pruning: record previous build's owned Verso pages before rebuild,
  -- then verify only unchanged pages retired by the rebuild are deleted.
  -- 1. Fresh-build control: empty pre-build snapshot never deletes anything (including
  --    stock Verso pages installed via `extraFilesHtml`).
  let extraFile := html / "Supplement" / "index.html"
  IO.FS.createDirAll (html / "Supplement")
  IO.FS.writeFile extraFile legacyV436Html
  unless (← VersoBlueprint.Vbp.pruneRetiredHtmlRoutes html #[]).isEmpty &&
      (← extraFile.pathExists) do
    throw <| IO.userError "Fresh-build pruning must not delete any files"
  -- 2. Re-generate original doc into a fresh fixture to test full pre/post rebuild pruning,
  --    including `./Current-Chapter` canonicalization, `extraFilesHtml`, overwritten retired
  --    paths, non-dangling symlinks, symlinked html-multi root, and outer manifest isolation.
  let site2 ← freshVbpFixtureRoot
  let html2 := site2 / "html-multi"
  let config2 : Verso.Genre.Manual.RenderConfig := {
    destination := site2, htmlDepth := 2, emitHtmlSingle := .no, features := {} }
  let generate2 text := Informal.PreviewManifest.blueprintMainWithPreviewData text []
    (by exact extension_impls%) (config := config2)
  let (_, c1) ← IO.FS.withIsolatedStreams <| generate2 originalRouteDoc.toPart
  unless c1 == 0 do throw <| IO.userError "Second route fixture failed initial render"
  -- Add a `file := "./Current-Chapter"` style non-canonical address to xref.json to verify
  -- canonical route normalization in both snapshot/prune and checkHtmlRoutes.
  let extraHtml2 := html2 / "Supplement" / "index.html"
  IO.FS.createDirAll (html2 / "Supplement")
  IO.FS.writeFile extraHtml2 legacyV436Html
  let userNote := html2 / "Old-Chapter" / "notes.txt"
  IO.FS.writeFile userNote "keep user file"
  let absSite2 ← IO.FS.realPath site2
  let externalTarget := absSite2 / "external-symlink-target"
  IO.FS.createDirAll externalTarget
  IO.FS.writeFile (externalTarget / "index.html") legacyV436Html
  let lnDirOut ← IO.Process.output {
    cmd := "ln", args := #["-s", externalTarget.toString, (html2 / "Linked-Chapter").toString] }
  unless lnDirOut.exitCode == 0 do
    throw <| IO.userError s!"Failed to create Linked-Chapter symlink: {lnDirOut.stderr}"
  let symlinkIndexDir := html2 / "Linked-Index"
  IO.FS.createDirAll symlinkIndexDir
  let lnIdxOut ← IO.Process.output {
    cmd := "ln", args := #["-s", (externalTarget / "index.html").toString, (symlinkIndexDir / "index.html").toString] }
  unless lnIdxOut.exitCode == 0 do
    throw <| IO.userError s!"Failed to create Linked-Index symlink: {lnIdxOut.stderr}"
  -- Verify both symlinks actually resolve (not dangling) before pruning.
  unless (← (html2 / "Linked-Chapter" / "index.html").pathExists) &&
      (← (symlinkIndexDir / "index.html").pathExists) do
    throw <| IO.userError "Symlink test fixtures must resolve before pruning"
  -- Snapshot previous build's owned routes BEFORE rebuild.
  let preSnapshot ← VersoBlueprint.Vbp.snapshotOwnedHtmlRoutes html2
  unless preSnapshot.map (·.route) == #[
      "/Old-Chapter/",
      "/Old-Chapter/Old-Section/",
      "/Removed-Chapter/"] do
    throw <| IO.userError s!"Unexpected pre-build owned route snapshot: {repr (preSnapshot.map (·.route))}"
  -- Remove the Build 1 receipt so `generate2` does not auto-prune before the low-level
  -- `pruneRetiredHtmlRoutes` assertions below (end-to-end auto-pruning is tested in 3, 4, and 7).
  IO.FS.removeFile (site2 / VersoBlueprint.Vbp.committedOwnedRoutesFilename)
  -- Rebuild with renamed chapter, plus simulate `extraFilesHtml` overwriting `/Removed-Chapter/index.html`
  -- with fresh content during the current build (must NOT be pruned).
  let (_, c2) ← IO.FS.withIsolatedStreams <| generate2 rebuiltRouteDoc.toPart
  unless c2 == 0 do throw <| IO.userError "Second route fixture failed rebuild"
  let replacedHtml := legacyV436Html ++ "<!-- replaced by current build -->\n"
  IO.FS.writeFile (html2 / "Removed-Chapter" / "index.html") replacedHtml
  -- Rewrite `/Renamed-Chapter/` in xref.json to `/./Renamed-Chapter/` to verify canonical matching.
  let xref2Path := html2 / "xref.json"
  let xref2Text ← IO.FS.readFile xref2Path
  IO.FS.writeFile xref2Path (xref2Text.replace "\"/Renamed-Chapter/\"" "\"/./Renamed-Chapter/\"")
  -- Put a decoy outer manifest at `site2/-verso-data/blueprint-manifest.json` + outer `Old-Chapter/index.html`
  -- to verify pruning `<output>/html-multi` never touches an outer site.
  IO.FS.createDirAll (site2 / "-verso-data")
  IO.FS.writeFile (site2 / "-verso-data" / Informal.PreviewManifest.manifestFilename) "{}"
  IO.FS.createDirAll (site2 / "Old-Chapter")
  IO.FS.writeFile (site2 / "Old-Chapter" / "index.html") legacyV436Html
  -- Prune retired routes on `html2` only.
  let pruned ← VersoBlueprint.Vbp.pruneRetiredHtmlRoutes html2 preSnapshot
  unless pruned == #["/Old-Chapter/", "/Old-Chapter/Old-Section/"] do
    throw <| IO.userError s!"Unexpected pruned retired routes: {repr pruned}"
  unless !(← (html2 / "Old-Chapter" / "Old-Section").pathExists) &&
      !(← (html2 / "Old-Chapter" / "index.html").pathExists) &&
      (← IO.FS.readFile userNote) == "keep user file" &&
      (← (html2 / "Renamed-Chapter" / "index.html").pathExists) &&
      (← IO.FS.readFile extraHtml2) == legacyV436Html &&
      (← IO.FS.readFile (html2 / "Removed-Chapter" / "index.html")) == replacedHtml &&
      (← IO.FS.readFile (site2 / "Old-Chapter" / "index.html")) == legacyV436Html &&
      (← (html2 / "Linked-Chapter" / "index.html").pathExists) &&
      (← (symlinkIndexDir / "index.html").pathExists) &&
      (← (externalTarget / "index.html").pathExists) do
    throw <| IO.userError "Retired route pruning removed preserved content or missed retired routes"
  -- Verify `checkHtmlRoutes` canonicalizes `/./Renamed-Chapter/` and does NOT flag it stale.
  let remainingAudit ← VersoBlueprint.Vbp.checkHtmlRoutes html2
  unless !remainingAudit.any (·.contains "Renamed-Chapter") &&
      !remainingAudit.any (·.contains "Old-Chapter") do
    throw <| IO.userError s!"Canonicalized current route or pruned route appeared in audit: {repr remainingAudit}"
  -- Verify symlinked `html-multi` root is skipped safely with zero deletions.
  let symlinkRoot := site2 / "linked-html-multi"
  let lnRootOut ← IO.Process.output {
    cmd := "ln", args := #["-s", (absSite2 / "html-multi").toString, symlinkRoot.toString] }
  unless lnRootOut.exitCode == 0 do
    throw <| IO.userError s!"Failed to create linked-html-multi symlink: {lnRootOut.stderr}"
  unless (← VersoBlueprint.Vbp.snapshotOwnedHtmlRoutes symlinkRoot).isEmpty &&
      (← VersoBlueprint.Vbp.pruneRetiredHtmlRoutes symlinkRoot preSnapshot).isEmpty do
    throw <| IO.userError "Symlinked html-multi root must be skipped safely"
  -- Verify unsafe `..` and drive-qualified `C:` routes in xref.json abort pruning
  -- before any deletion, and direct drive-qualified segments are rejected by containment.
  for badRoute in #["/../Escape/", "/C:Escape/", "/C:/Escape/"] do
    IO.FS.writeFile xref2Path (xref2Text.replace "\"/Renamed-Chapter/\"" s!"\"{badRoute}\"")
    let rejectedUnsafe ←
      try
        discard <| VersoBlueprint.Vbp.pruneRetiredHtmlRoutes html2 preSnapshot
        pure false
      catch _ =>
        pure true
    unless rejectedUnsafe do
      throw <| IO.userError s!"Unsafe route '{badRoute}' in xref.json must abort pruning"
  IO.FS.writeFile xref2Path xref2Text
  -- Test direct drive-qualified route rejection purely in memory/input without ever
  -- calling `FilePath.join` on a drive-qualified string in the test fixture.
  let driveOwned : VersoBlueprint.Vbp.OwnedHtmlRoute := {
    route := "/C:Escape/"
    segments := #["C:Escape"]
    byteSize := 0
    modifiedSec := 0
    modifiedNsec := 0
    contentSha256 := ""
  }
  unless (← VersoBlueprint.Vbp.pruneRetiredHtmlRoutes html2 #[driveOwned]).isEmpty do
    throw <| IO.userError "Direct drive-qualified OwnedHtmlRoute must be rejected by containment"
  match (Lean.fromJson? (Lean.toJson driveOwned) : Except String VersoBlueprint.Vbp.OwnedHtmlRoute) with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError "FromJson OwnedHtmlRoute must reject drive-qualified routes"
  -- Idempotence on valid xref.json: second prune returns empty.
  unless (← VersoBlueprint.Vbp.pruneRetiredHtmlRoutes html2 preSnapshot).isEmpty do
    throw <| IO.userError "Second prune with same snapshot must be idempotent"
  -- 3. Owned routes replaced by symlinks between snapshot and prune must be visited and
  --    skipped without deleting either the symlinks or their external targets.
  let site3 ← freshVbpFixtureRoot
  let html3 := site3 / "html-multi"
  let config3 : Verso.Genre.Manual.RenderConfig := {
    destination := site3, htmlDepth := 2, emitHtmlSingle := .no, features := {} }
  let generate3 text := Informal.PreviewManifest.blueprintMainWithPreviewData text []
    (by exact extension_impls%) (config := config3)
  let (_, c3a) ← IO.FS.withIsolatedStreams <| generate3 originalRouteDoc.toPart
  unless c3a == 0 do throw <| IO.userError "Third route fixture failed initial render"
  let preOwned3 ← VersoBlueprint.Vbp.snapshotOwnedHtmlRoutes html3
  let absSite3 ← IO.FS.realPath site3
  let extOwnedDir := absSite3 / "ext-owned-dir"
  IO.FS.createDirAll extOwnedDir
  let extOwnedFile := absSite3 / "ext-owned-index.html"
  -- Copy the exact owned bytes (preserving metadata would not even be needed if symlink is rejected).
  IO.FS.writeBinFile (extOwnedDir / "index.html") (← IO.FS.readBinFile (html3 / "Old-Chapter" / "index.html"))
  IO.FS.writeBinFile extOwnedFile (← IO.FS.readBinFile (html3 / "Removed-Chapter" / "index.html"))
  -- Replace owned `/Old-Chapter/` directory and owned `/Removed-Chapter/index.html` with symlinks.
  IO.FS.removeDirAll (html3 / "Old-Chapter")
  let lnOwnedDir ← IO.Process.output {
    cmd := "ln", args := #["-s", extOwnedDir.toString, (html3 / "Old-Chapter").toString] }
  unless lnOwnedDir.exitCode == 0 do
    throw <| IO.userError s!"Failed to replace owned directory with symlink: {lnOwnedDir.stderr}"
  IO.FS.removeFile (html3 / "Removed-Chapter" / "index.html")
  let lnOwnedIdx ← IO.Process.output {
    cmd := "ln", args := #["-s", extOwnedFile.toString, (html3 / "Removed-Chapter" / "index.html").toString] }
  unless lnOwnedIdx.exitCode == 0 do
    throw <| IO.userError s!"Failed to replace owned index.html with symlink: {lnOwnedIdx.stderr}"
  let (_, c3b) ← IO.FS.withIsolatedStreams <| generate3 rebuiltRouteDoc.toPart
  unless c3b == 0 do throw <| IO.userError "Third route fixture failed rebuild"
  let pruned3 ← VersoBlueprint.Vbp.pruneRetiredHtmlRoutes html3 preOwned3
  unless pruned3.isEmpty &&
      (← (html3 / "Old-Chapter" / "index.html").pathExists) &&
      (← (html3 / "Removed-Chapter" / "index.html").pathExists) &&
      (← (extOwnedDir / "index.html").pathExists) &&
      (← extOwnedFile.pathExists) do
    throw <| IO.userError s!"Pruning deleted an owned route replaced by a symlink: {repr pruned3}"
-- 4. Post-build committed ownership receipt, shared lock, path canonicalization, & permissions.
open Verso Genre Manual in
#eval show IO Unit from do
  let legacyV436Html :=
    "<!DOCTYPE html>\n<html><head><script>(function(){\n" ++
    "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;\n" ++
    "})()</script><base href=\"./../\"/><title>Legacy v4.36</title></head></html>\n"
  let site4 ← freshVbpFixtureRoot
  let html4 := site4 / "html-multi"
  let config4 : Verso.Genre.Manual.RenderConfig := {
    destination := site4, htmlDepth := 2, emitHtmlSingle := .no, features := {} }
  let generate4 text := Informal.PreviewManifest.blueprintMainWithPreviewData text []
    (by exact extension_impls%) (config := config4)
  let lockDir ← freshVbpFixtureRoot
  let lockPath4 ← VersoBlueprint.Vbp.buildLockPath lockDir site4
  let receipt4 := site4 / VersoBlueprint.Vbp.committedOwnedRoutesFilename
  -- Build 1: succeeds and commits the ownership receipt inside `site4`.
  let pruned4a ← VersoBlueprint.Vbp.withBuildOutputLock lockDir site4 do
    let probe ← IO.FS.Handle.mk lockPath4 .append
    if (← probe.tryLock (exclusive := true)) then
      let _ ← probe.unlock.toBaseIO
      throw <| IO.userError "withBuildOutputLock failed to hold exclusive lock"
    let prev ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4
    unless prev.isEmpty do
      throw <| IO.userError "Fresh output must start with empty committed routes"
    let (_, c4a) ← IO.FS.withIsolatedStreams <| generate4 originalRouteDoc.toPart
    unless c4a == 0 do throw <| IO.userError "Fourth route fixture failed initial render"
    VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site4 html4 prev
  unless pruned4a.isEmpty && (← receipt4.pathExists) do
    throw <| IO.userError "Initial successful build must commit owned HTML route receipt"
  let committed4 ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4
  unless committed4.map (·.route) == #["/Old-Chapter/", "/Old-Chapter/Old-Section/", "/Removed-Chapter/"] do
    throw <| IO.userError s!"Unexpected committed routes after Build 1: {repr (committed4.map (·.route))}"
  -- Verify lock is released after `withBuildOutputLock` exits.
  let postLockProbe ← IO.FS.Handle.mk lockPath4 .append
  unless (← postLockProbe.tryLock (exclusive := true)) do
    throw <| IO.userError "withBuildOutputLock did not release lock on exit"
  postLockProbe.unlock
  -- Simulate a failed Build 2 that overwrote `xref.json` with a `/Supplement/` route
  -- pointing at a pre-existing stock-format supplement page (must NOT be adopted on retry).
  let supplement4 := html4 / "Supplement" / "index.html"
  IO.FS.createDirAll (html4 / "Supplement")
  IO.FS.writeFile supplement4 legacyV436Html
  IO.FS.writeFile (html4 / "xref.json")
    "{\"Verso.Genre.Manual.section\":{\"contents\":{\"s\":[{\"address\":\"/\"},{\"address\":\"/Supplement/\"}]}}}"
  -- Retry loads the committed receipt (independent of workspace `.lake/build` state).
  let retryPrev4 ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4
  unless retryPrev4.map (·.route) == #["/Old-Chapter/", "/Old-Chapter/Old-Section/", "/Removed-Chapter/"] do
    throw <| IO.userError s!"Retry must keep committed receipt authoritative: {repr (retryPrev4.map (·.route))}"
  -- Verify missing xref.json AND missing root section retain the committed receipt when cleanup skips.
  IO.FS.removeFile (html4 / "xref.json")
  unless (← VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site4 html4 retryPrev4).isEmpty &&
      (← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4) == retryPrev4 do
    throw <| IO.userError "Skipped cleanup on missing xref.json must retain committed receipt"
  IO.FS.writeFile (html4 / "xref.json")
    "{\"Verso.Genre.Manual.section\":{\"contents\":{\"only\":[{\"address\":\"/Renamed-Chapter/\"}]}}}"
  unless (← VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site4 html4 retryPrev4).isEmpty &&
      (← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4) == retryPrev4 do
    throw <| IO.userError "Skipped cleanup on xref.json without root '/' must retain committed receipt"
  -- Verify corrupt xref.json failure also preserves the committed receipt.
  IO.FS.writeFile (html4 / "xref.json") "{broken"
  let pruneFailed ←
    try
      discard <| VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site4 html4 retryPrev4
      pure false
    catch _ =>
      pure true
  unless pruneFailed && (← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4) == retryPrev4 do
    throw <| IO.userError "Pruning failure must preserve committed ownership receipt"
  -- Now run a successful retry rebuild: `blueprintMainWithPreviewData` automatically prunes
  -- `/Old-Chapter/` etc., preserves `/Supplement/`, and updates the receipt to only the new routes.
  let (_, c4b) ← IO.FS.withIsolatedStreams <| generate4 rebuiltRouteDoc.toPart
  unless c4b == 0 do throw <| IO.userError "Fourth route fixture failed retry rebuild"
  let updated4 ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4
  unless !(← (html4 / "Old-Chapter").pathExists) &&
      !(← (html4 / "Removed-Chapter").pathExists) &&
      (← (html4 / "Renamed-Chapter" / "index.html").pathExists) &&
      updated4.map (·.route) == #["/Renamed-Chapter/"] &&
      (← IO.FS.readFile supplement4) == legacyV436Html do
    throw <| IO.userError s!"Retry cleanup failed: updated={repr (updated4.map (·.route))}"
  -- Build 3 with only root `/` retires `/Renamed-Chapter/` and removes the receipt file cleanly.
  IO.FS.writeFile (html4 / "xref.json")
    "{\"Verso.Genre.Manual.section\":{\"contents\":{\"root\":[{\"address\":\"/\"}]}}}"
  let pruned4c ← VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site4 html4 updated4
  unless pruned4c == #["/Renamed-Chapter/"] &&
      !(← receipt4.pathExists) &&
      (← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site4).isEmpty do
    throw <| IO.userError s!"Expected empty-subroute commit to clear receipt: pruned={repr pruned4c}"
  -- 5. Nonexistent first build & path canonicalization:
  --    locking and reading receipts never create `site5`; missing-tail `..`, `.`, trailing `/`,
  --    and valid symlinks produce identical lock keys; dangling symlinks are rejected;
  --    failed first build writing partial `xref.json` + `/Supplement/` never deletes `/Supplement/`
  --    on retry (even across `lake clean` or a second workspace).
  let site5Parent ← freshVbpFixtureRoot
  IO.FS.createDirAll site5Parent
  let site5 := site5Parent / "site"
  let html5 := site5 / "html-multi"
  let key5Before ← VersoBlueprint.Vbp.canonicalOutputPathKey site5
  let key5Dot ← VersoBlueprint.Vbp.canonicalOutputPathKey (site5 / ".")
  let key5Slash ← VersoBlueprint.Vbp.canonicalOutputPathKey (System.FilePath.mk s!"{site5}/")
  let key5MissingDotDot ← VersoBlueprint.Vbp.canonicalOutputPathKey (site5Parent / "new-parent" / ".." / "site")
  unless key5Before == key5Dot && key5Before == key5Slash && key5Before == key5MissingDotDot do
    throw <| IO.userError "canonicalOutputPathKey must normalize '.', trailing '/', and missing-tail '..' before creation"
  -- Fresh ASCII case aliases and cross-boundary Unicode normalization / case-folding /
  -- ignorable aliases must serialize unconditionally even inside an empty parent directory,
  -- while distinct pure-ASCII sibling destinations run concurrently. Exercise the pure-ASCII
  -- concurrency assertions inside an exclusively created `IO.FS.withTempDir` (independent of
  -- whether the checkout path itself contains non-ASCII characters), and also cover a non-ASCII
  -- ancestor directory.
  IO.FS.withTempDir fun tmpDir => do
    let emptyParent ← VersoBlueprint.Vbp.resolveCanonicalOutputPath tmpDir
    let isVerifiedAsciiRoot := !emptyParent.toString.toList.any (·.val >= 128)
    let aliasLockDir ← freshVbpFixtureRoot
    let keyEmptyLower ← VersoBlueprint.Vbp.canonicalOutputPathKey (emptyParent / "site")
    let keyEmptyUpper ← VersoBlueprint.Vbp.canonicalOutputPathKey (emptyParent / "Site")
    let keySiblingA ← VersoBlueprint.Vbp.canonicalOutputPathKey (emptyParent / "site-a")
    let keySiblingB ← VersoBlueprint.Vbp.canonicalOutputPathKey (emptyParent / "site-b")
    unless keyEmptyLower == keyEmptyUpper && keySiblingA != keySiblingB do
      throw <| IO.userError "canonicalOutputPathKey must coalesce ASCII case aliases while separating distinct ASCII paths"
    let lockConflict (held other : System.FilePath) : IO Bool :=
      VersoBlueprint.Vbp.withBuildOutputLock aliasLockDir held do
        return (← VersoBlueprint.Vbp.tryWithBuildOutputLock aliasLockDir other (pure ())).isNone
    let lockPathAsciiK ← VersoBlueprint.Vbp.buildLockPath aliasLockDir (emptyParent / "K")
    let lockPathKelvin ← VersoBlueprint.Vbp.buildLockPath aliasLockDir (emptyParent / "K")
    let lockPathEcoleUpper ← VersoBlueprint.Vbp.buildLockPath aliasLockDir (emptyParent / "École")
    let lockPathEcoleNfd ← VersoBlueprint.Vbp.buildLockPath aliasLockDir (emptyParent / "e\u0301cole")
    unless lockPathKelvin == VersoBlueprint.Vbp.buildNonAsciiBarrierLockPath aliasLockDir &&
        lockPathEcoleUpper == lockPathKelvin &&
        lockPathEcoleNfd == lockPathKelvin do
      throw <| IO.userError "buildLockPath must route non-ASCII destinations to the shared/exclusive barrier lock"
    if isVerifiedAsciiRoot then
      unless lockPathAsciiK != lockPathKelvin &&
          !(← lockConflict (emptyParent / "site-a") (emptyParent / "site-b")) do
        throw <| IO.userError "pure-ASCII sibling destinations under an ASCII root must use per-path locks and run concurrently"
    unless (← lockConflict (emptyParent / "site") (emptyParent / "Site")) &&
        (← lockConflict (emptyParent / "K") (emptyParent / "K")) &&
        (← lockConflict (emptyParent / "K") (emptyParent / "K")) &&
        (← lockConflict (emptyParent / "site") (emptyParent / "ſite")) &&
        (← lockConflict (emptyParent / "ab") (emptyParent / "a\u200cb")) &&
        (← lockConflict (emptyParent / "École") (emptyParent / "école")) &&
        (← lockConflict (emptyParent / "École") (emptyParent / "e\u0301cole")) do
      throw <| IO.userError "withBuildOutputLock must serialize ASCII case and Unicode cross-boundary aliases (including K/K)"
    -- Destinations under a non-ASCII ancestor directory must also route to the barrier lock and serialize.
    let nonAsciiAncestor := emptyParent / "É-ancestor"
    let lockPathNonAsciiAncA ← VersoBlueprint.Vbp.buildLockPath aliasLockDir (nonAsciiAncestor / "site-a")
    let lockPathNonAsciiAncB ← VersoBlueprint.Vbp.buildLockPath aliasLockDir (nonAsciiAncestor / "site-b")
    unless lockPathNonAsciiAncA == VersoBlueprint.Vbp.buildNonAsciiBarrierLockPath aliasLockDir &&
        lockPathNonAsciiAncB == lockPathNonAsciiAncA &&
        (← lockConflict (nonAsciiAncestor / "site-a") (nonAsciiAncestor / "site-b")) do
      throw <| IO.userError "destinations under a non-ASCII ancestor must serialize via the barrier lock"
    IO.FS.createDirAll (emptyParent / "École")
    unless (← lockConflict (emptyParent / "École") (emptyParent / "école")) &&
        (← lockConflict (emptyParent / "École") (emptyParent / "e\u0301cole")) &&
        (← VersoBlueprint.Vbp.tryWithBuildOutputLock aliasLockDir (emptyParent / "K") (pure ())).isSome &&
        (← VersoBlueprint.Vbp.tryWithBuildOutputLock aliasLockDir (emptyParent / "K") (pure ())).isSome do
      throw <| IO.userError "withBuildOutputLock must preserve Unicode serialization after creation and release locks on exit"
  -- Windows drive-relative paths are rejected; drive-rooted and UNC roots are preserved.
  unless !(VersoBlueprint.Vbp.validateOutputPathSyntax "C:site" (isWin := true)).isOk &&
      !(VersoBlueprint.Vbp.validateOutputPathSyntax "C:" (isWin := true)).isOk &&
      !(VersoBlueprint.Vbp.validateOutputPathSyntax "\\site" (isWin := true)).isOk &&
      !(VersoBlueprint.Vbp.validateOutputPathSyntax "/site" (isWin := true)).isOk &&
      (VersoBlueprint.Vbp.validateOutputPathSyntax "C:\\site" (isWin := true)).isOk &&
      (VersoBlueprint.Vbp.validateOutputPathSyntax "C:/site" (isWin := true)).isOk &&
      (VersoBlueprint.Vbp.validateOutputPathSyntax "\\\\server\\share\\site" (isWin := true)).isOk &&
      (VersoBlueprint.Vbp.validateOutputPathSyntax "site" (isWin := true)).isOk &&
      (VersoBlueprint.Vbp.validateOutputPathSyntax "C:site" (isWin := false)).isOk &&
      VersoBlueprint.Vbp.splitAbsolutePathRoot "/a//./b/" (isWin := false) == ("/", #["a", "b"]) &&
      VersoBlueprint.Vbp.splitAbsolutePathRoot "c:/Users/./out/" (isWin := true) == ("C:\\", #["Users", "out"]) &&
      VersoBlueprint.Vbp.splitAbsolutePathRoot "\\\\server\\share\\dir\\..\\site\\" (isWin := true) ==
        ("\\\\server\\share", #["dir", "..", "site"]) do
    throw <| IO.userError "Windows path syntax validation or splitAbsolutePathRoot failed"
  -- Default POSIX lock dir lives under `/tmp` with a single numeric UID identity (independent of `TMPDIR` / `PATH`).
  if !System.Platform.isWindows then
    let defaultLock ← VersoBlueprint.Vbp.defaultBuildLockDir
    let prefixStr := "/tmp/verso-blueprint-vbp-locks-uid-"
    let suffix := (defaultLock.toString.drop prefixStr.length).toString
    unless defaultLock.toString.startsWith prefixStr && !suffix.isEmpty && suffix.toList.all Char.isDigit do
      throw <| IO.userError s!"Unexpected POSIX defaultBuildLockDir: {defaultLock}"
  -- Dangling symlink in output path must be rejected explicitly.
  let danglingLink := site5Parent / "dangling-site"
  let lnDangling ← IO.Process.output {
    cmd := "ln", args := #["-s", (site5Parent / "nonexistent-target").toString, danglingLink.toString] }
  unless lnDangling.exitCode == 0 do
    throw <| IO.userError s!"Failed to create dangling symlink fixture: {lnDangling.stderr}"
  let danglingRejected ←
    try
      discard <| VersoBlueprint.Vbp.canonicalOutputPathKey danglingLink
      pure false
    catch _ =>
      pure true
  unless danglingRejected do
    throw <| IO.userError "canonicalOutputPathKey must reject dangling symlinks"
  let lockPath5Before ← VersoBlueprint.Vbp.buildLockPath lockDir site5
  let freshPrev1 ← VersoBlueprint.Vbp.withBuildOutputLock lockDir site5 do
    let probe ← IO.FS.Handle.mk lockPath5Before .append
    if (← probe.tryLock (exclusive := true)) then
      let _ ← probe.unlock.toBaseIO
      throw <| IO.userError "First-build lock failed to hold exclusive lock before outputDir exists"
    VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site5
  if ← site5.pathExists then
    throw <| IO.userError "First-build lock and receipt load must not create missing outputDir"
  unless freshPrev1.isEmpty do
    throw <| IO.userError "Fresh build with no receipt must load empty previous routes"
  -- Simulate a failed first build that created `new-parent`, `site5/html-multi/xref.json`,
  -- and `/Supplement/index.html` without committing any receipt.
  IO.FS.createDirAll (site5Parent / "new-parent")
  IO.FS.createDirAll (html5 / "Supplement")
  IO.FS.writeFile (html5 / "Supplement" / "index.html") legacyV436Html
  IO.FS.writeFile (html5 / "xref.json")
    "{\"Verso.Genre.Manual.section\":{\"contents\":{\"s\":[{\"address\":\"/\"},{\"address\":\"/Supplement/\"}]}}}"
  -- Lock path must stay identical after `site5` and `new-parent` exist, and via a valid symlink alias.
  let validLink := site5Parent / "site-link"
  let lnValid ← IO.Process.output {
    cmd := "ln", args := #["-s", "site", validLink.toString] }
  unless lnValid.exitCode == 0 do
    throw <| IO.userError s!"Failed to create valid symlink fixture: {lnValid.stderr}"
  let lockPath5After ← VersoBlueprint.Vbp.buildLockPath lockDir site5
  let lockPath5DotDotAfter ← VersoBlueprint.Vbp.buildLockPath lockDir (site5Parent / "new-parent" / ".." / "site")
  let lockPath5Symlink ← VersoBlueprint.Vbp.buildLockPath lockDir validLink
  let lockPath5UpperAfter ← VersoBlueprint.Vbp.buildLockPath lockDir (site5Parent / "Site")
  unless lockPath5After == lockPath5Before &&
      lockPath5DotDotAfter == lockPath5Before &&
      lockPath5Symlink == lockPath5Before &&
      lockPath5UpperAfter == lockPath5Before do
    throw <| IO.userError "buildLockPath must stay identical after creation, through '..', case aliases, and valid symlinks"
  -- Retry after failed first build: still no committed receipt, so `/Supplement/` is never adopted or deleted.
  let freshPrev2 ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site5
  unless freshPrev2.isEmpty do
    throw <| IO.userError s!"Failed first build must not leave committed routes: {repr (freshPrev2.map (·.route))}"
  IO.FS.writeFile (html5 / "xref.json")
    "{\"Verso.Genre.Manual.section\":{\"contents\":{\"s\":[{\"address\":\"/\"}]}}}"
  let freshPruned ← VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site5 html5 freshPrev2
  unless freshPruned.isEmpty &&
      !(← (site5 / VersoBlueprint.Vbp.committedOwnedRoutesFilename).pathExists) &&
      (← (html5 / "Supplement" / "index.html").pathExists) do
    throw <| IO.userError "Fresh-build retry must preserve partial failed-first-build supplement"
  -- 6. Permission errors during snapshot, pruning, or path key canonicalization must propagate
  --    and never clobber an existing committed receipt (skipped when running as root).
  if let .ok idOut ← (IO.Process.output { cmd := "id", args := #["-u"] }).toBaseIO then
    if idOut.exitCode == 0 && idOut.stdout.trimAscii.toString != "0" then
    let chmod (mode : String) (p : System.FilePath) : IO Unit := do
      let out ← IO.Process.output { cmd := "chmod", args := #[mode, p.toString] }
      unless out.exitCode == 0 do
        throw <| IO.userError s!"chmod {mode} {p} failed: {out.stderr}"
    let routeTable (urls : List String) : String :=
      let items := String.intercalate "," (urls.map fun u => s!"\{\"address\":\"{u}\"}")
      "{\"Verso.Genre.Manual.section\":{\"contents\":{\"t\":[" ++ items ++ "]}}}"
    -- 6a. Unreadable index.html during post-build snapshot throws without writing a receipt.
    let site6a ← freshVbpFixtureRoot
    let html6a := site6a / "html-multi"
    let receipt6a := site6a / VersoBlueprint.Vbp.committedOwnedRoutesFilename
    for name in #["Old", "Other"] do
      IO.FS.createDirAll (html6a / name)
      IO.FS.writeFile (html6a / name / "index.html") legacyV436Html
    IO.FS.writeFile (html6a / "xref.json") (routeTable ["/", "/Old/", "/Other/"])
    let blockedFile := html6a / "Other" / "index.html"
    try
      chmod "000" blockedFile
      let threw ←
        try
          discard <| VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site6a html6a #[]
          pure false
        catch _ =>
          pure true
      unless threw && !(← receipt6a.pathExists) do
        throw <| IO.userError "Unreadable index.html during commit must throw without writing a receipt"
    finally
      let _ ← (chmod "644" blockedFile).toBaseIO
    discard <| VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site6a html6a #[]
    let recovered6a ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site6a
    unless recovered6a.map (·.route) == #["/Old/", "/Other/"] do
      throw <| IO.userError s!"Expected both routes committed after restoring permissions: {repr (recovered6a.map (·.route))}"
    -- 6b. Inaccessible route directory during prune throws and retains the prior committed receipt.
    let site6b ← freshVbpFixtureRoot
    let html6b := site6b / "html-multi"
    for name in #["Old", "Other"] do
      IO.FS.createDirAll (html6b / name)
      IO.FS.writeFile (html6b / name / "index.html") legacyV436Html
    IO.FS.writeFile (html6b / "xref.json") (routeTable ["/", "/Old/", "/Other/"])
    discard <| VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site6b html6b #[]
    let prev6b ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site6b
    IO.FS.writeFile (html6b / "xref.json") (routeTable ["/"])
    let blockedDir := html6b / "Other"
    try
      chmod "000" blockedDir
      let threw ←
        try
          discard <| VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site6b html6b prev6b
          pure false
        catch _ =>
          pure true
      unless threw && (← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site6b) == prev6b do
        throw <| IO.userError "Inaccessible route dir during prune must throw and retain committed receipt"
    finally
      let _ ← (chmod "700" blockedDir).toBaseIO
    let retryPrev6b ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site6b
    let retryPruned6b ← VersoBlueprint.Vbp.commitRetiredAndOwnedHtmlRoutes site6b html6b retryPrev6b
    unless retryPruned6b == #["/Other/"] &&
        !(← (site6b / VersoBlueprint.Vbp.committedOwnedRoutesFilename).pathExists) &&
        (← VersoBlueprint.Vbp.checkHtmlRoutes site6b).isEmpty do
      throw <| IO.userError s!"Expected /Other/ pruned on retry after restoring permissions: {repr retryPruned6b}"
    -- 6c. `canonicalOutputPathKey` propagates permission errors.
    let lockedParent := site6b / "locked-parent"
    IO.FS.createDirAll lockedParent
    chmod "000" lockedParent
    try
      let failed6c ←
        try
          discard <| VersoBlueprint.Vbp.canonicalOutputPathKey (lockedParent / "child")
          pure false
        catch _ =>
          pure true
      unless failed6c do
        throw <| IO.userError "canonicalOutputPathKey must propagate permission errors"
    finally
      let _ ← (chmod "700" lockedParent).toBaseIO

-- 7. End-to-end `blueprintMainWithPreviewData` gating & canonical destination tests:
--    (a) Single-page (`emitHtmlMulti := .no`) and delayed (`emitHtmlMulti := .delay`) builds
--        must NEVER commit a stale `html-multi/xref.json` left by a failed first build;
--    (b) Rebuilding through `new-parent/../site` (with `new-parent` absent) resolves to
--        `site`, loads Build 1's receipt, prunes retired routes, and never creates `new-parent`.
open Verso Genre Manual in
#eval show IO Unit from do
  let legacyV436Html :=
    "<!DOCTYPE html>\n<html><head><script>(function(){\n" ++
    "  const {protocol:proto, host:hostName, pathname:path, search:srch, hash:hsh} = window.location;\n" ++
    "})()</script><base href=\"./../\"/><title>Legacy v4.36</title></head></html>\n"
  let site7Parent ← freshVbpFixtureRoot
  IO.FS.createDirAll site7Parent
  let site7 := site7Parent / "site"
  let html7 := site7 / "html-multi"
  let receipt7 := site7 / VersoBlueprint.Vbp.committedOwnedRoutesFilename
  -- Simulate a failed first build leaving `html-multi/xref.json` + `/Supplement/index.html`
  -- with no committed receipt.
  IO.FS.createDirAll (html7 / "Supplement")
  IO.FS.writeFile (html7 / "Supplement" / "index.html") legacyV436Html
  IO.FS.writeFile (html7 / "xref.json")
    "{\"Verso.Genre.Manual.section\":{\"contents\":{\"s\":[{\"address\":\"/\"},{\"address\":\"/Supplement/\"}]}}}"
  -- Run a successful single-page-only build (`emitHtmlMulti := .no`).
  let singleCfg7 : Verso.Genre.Manual.RenderConfig := {
    destination := site7, htmlDepth := 2, emitHtmlSingle := .immediately, emitHtmlMulti := .no, features := {} }
  let (_, c7Single) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMainWithPreviewData originalRouteDoc.toPart []
      (by exact extension_impls%) (config := singleCfg7)
  unless c7Single == 0 && !(← receipt7.pathExists) &&
      (← (html7 / "Supplement" / "index.html").pathExists) do
    throw <| IO.userError "Single-page build must not commit stale html-multi xref.json"
  -- Run a successful delayed multi-page build (`emitHtmlMulti := .delay ...`).
  let delayPath7 := site7Parent / "delayed-multi.bin"
  let delayCfg7 : Verso.Genre.Manual.RenderConfig := {
    destination := site7, htmlDepth := 2, emitHtmlSingle := .no, emitHtmlMulti := .delay delayPath7, features := {} }
  let (_, c7Delay) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMainWithPreviewData originalRouteDoc.toPart []
      (by exact extension_impls%) (config := delayCfg7)
  unless c7Delay == 0 && !(← receipt7.pathExists) &&
      (← (html7 / "Supplement" / "index.html").pathExists) do
    throw <| IO.userError "Delayed multi-page build must not commit stale html-multi xref.json"
  -- Now run a real multi-page build (Build 1): `/Supplement/` must still be preserved, and
  -- Build 1's own routes are committed to the receipt.
  let multiCfg7 : Verso.Genre.Manual.RenderConfig := {
    destination := site7, htmlDepth := 2, emitHtmlSingle := .no, emitHtmlMulti := .immediately, features := {} }
  let (_, c7Multi1) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMainWithPreviewData originalRouteDoc.toPart []
      (by exact extension_impls%) (config := multiCfg7)
  let committed7 ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site7
  unless c7Multi1 == 0 &&
      (← (html7 / "Supplement" / "index.html").pathExists) &&
      committed7.map (·.route) == #["/Old-Chapter/", "/Old-Chapter/Old-Section/", "/Removed-Chapter/"] do
    throw <| IO.userError s!"Multi-page Build 1 must preserve /Supplement/ and commit its own routes: {repr (committed7.map (·.route))}"
  -- Rebuild via `new-parent/../site` while `new-parent` does NOT exist: must resolve to `site`,
  -- prune Build 1's retired routes, update the receipt, preserve `/Supplement/`, and NOT create `new-parent`.
  let dotDotCfg7 : Verso.Genre.Manual.RenderConfig := {
    destination := site7Parent / "new-parent" / ".." / "site"
    htmlDepth := 2, emitHtmlSingle := .no, emitHtmlMulti := .immediately, features := {} }
  let (_, c7Multi2) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMainWithPreviewData rebuiltRouteDoc.toPart []
      (by exact extension_impls%) (config := dotDotCfg7)
  let committed7b ← VersoBlueprint.Vbp.loadCommittedOwnedHtmlRoutes site7
  unless c7Multi2 == 0 &&
      !(← (site7Parent / "new-parent").pathExists) &&
      !(← (html7 / "Old-Chapter").pathExists) &&
      !(← (html7 / "Removed-Chapter").pathExists) &&
      (← (html7 / "Renamed-Chapter" / "index.html").pathExists) &&
      (← (html7 / "Supplement" / "index.html").pathExists) &&
      committed7b.map (·.route) == #["/Renamed-Chapter/"] do
    throw <| IO.userError s!"Rebuild via new-parent/../site failed to prune or created new-parent: {repr (committed7b.map (·.route))}"
  -- Verify RouteHandoff roundtrip & cleanup.
  let handoffPath7 := site7Parent / "test.handoff.json"
  let initialHandoff : VersoBlueprint.Vbp.RouteHandoff := {
    lockedDestination := (← VersoBlueprint.Vbp.resolveCanonicalOutputPath site7).toString
  }
  VersoBlueprint.Vbp.writeRouteHandoff handoffPath7 initialHandoff
  unless (← VersoBlueprint.Vbp.readRouteHandoff handoffPath7) == initialHandoff do
    throw <| IO.userError "RouteHandoff roundtrip mismatch"
  let updatedHandoff := { initialHandoff with emittedMultiHtml := true }
  VersoBlueprint.Vbp.writeRouteHandoff handoffPath7 updatedHandoff
  unless (← VersoBlueprint.Vbp.readRouteHandoff handoffPath7) == updatedHandoff do
    throw <| IO.userError "RouteHandoff update mismatch"
  VersoBlueprint.Vbp.removeRouteHandoffIfExists handoffPath7
  let missingThrew ←
    try
      discard <| VersoBlueprint.Vbp.readRouteHandoff handoffPath7
      pure false
    catch _ =>
      pure true
  unless missingThrew do
    throw <| IO.userError "readRouteHandoff must throw after removal"

private def queryImplementation : Nat := by sorry

set_option verso.blueprint.project "ReviewA" in
@[blueprint "query-review" (docstring := false) (autoDeps := false)]
private theorem queryReviewA : True := by sorry

set_option verso.blueprint.project "ReviewB" in
@[blueprint "query-review" (docstring := false) (autoDeps := false)]
private theorem queryReviewB : True := by sorry

set_option verso.blueprint.project "ReviewA" in
@[blueprint "query-waiting" (docstring := false) (autoDeps := false) (proofUses := ["query-review"])]
private theorem queryWaiting : True := trivial

set_option verso.blueprint.project "Review.R5" in
@[blueprint "query-context-proof" (docstring := false) (autoDeps := false)]
private theorem queryContextProof : True := trivial

open Verso Genre Manual Informal in
#docs (Manual) resourceFreeDoc "Included node catalog" :=
:::::::
:::theorem "query-bodyless"
:::

:::definition "query-actionable" (lean := "queryImplementation")
This definition needs a native implementation.
:::

:::theorem "query-review"
This statement has unfinished proofs from two editions.
:::

:::theorem "query-waiting"
Its local proof passes but the selected proof prerequisite is unfinished.
The statement cites {uses "query-actionable"}[].
:::
:::::::

open Verso Genre Manual Informal in
#docs (Manual) catalogGraphDoc "Graph occurrence" :=
:::::::
{blueprint_graph}
:::::::

-- Query the persisted output of actual Manual traversal, with the exact same
-- included nodes in documents with and without a graph block.
open Verso Genre Manual in
#eval show IO Unit from do
  let plain := resourceFreeDoc.toPart
  let graphed := { plain with subParts := plain.subParts ++ catalogGraphDoc.toPart.subParts }
  let mut queues := #[]
  for doc in #[plain, graphed] do
    let site ← freshVbpFixtureRoot
    let config : Verso.Genre.Manual.RenderConfig := {
      destination := site, emitHtmlSingle := .no, features := {} }
    let (output, code) ← IO.FS.withIsolatedStreams <|
      Informal.PreviewManifest.blueprintMainWithPreviewData doc [] (by exact extension_impls%) (config := config)
    unless code == 0 do throw <| IO.userError s!"Could not generate included node fixture: {output}"
    let manifest ← VersoBlueprint.Vbp.readManifestForSite site
    let cache ← VersoBlueprint.Vbp.readHtmlCacheForSite site
    let some row := manifest.findNodeRow? "query-bodyless"
      | throw <| IO.userError "Missing included occurrence without a preview resource"
    unless row.primaryKey.isNone && row.bodyless.any (fun node => !node.title.isEmpty && node.href.isSome) &&
        row.assessment.isSome && (manifest.findQueryableEntriesByLabel "query-bodyless").isEmpty &&
        (VersoBlueprint.Vbp.checkGeneratedData (persistedFiles manifest cache)).isEmpty do
      throw <| IO.userError "A resource-free occurrence lost its semantic row or acquired a preview"
    let query (args : List String) :=
      match executeQuery manifest args with
      | .ok json => pure json
      | .error error => throw (IO.userError error)
    let labels ← query ["labels"]
    let stats ← query ["stats"]
    let node ← query ["node", "query-bodyless"]
    let status ← query ["status", "query-bodyless"]
    let queue ← query ["work-queue"]
    let backlog ← query ["prose-backlog"]
    let frontierBodyless ← query ["frontier", "query-bodyless"]
    let compactActionable ← query ["node-compact", "query-actionable"]
    let actionableStatus ← query ["status", "query-actionable"]
    let items := (jsonArrayField? queue "entries").getD #[]
    unless jsonArrayField? labels "labels" |>.any (fun rows => rows.size == 4 &&
        jsonArrayHasStringField rows "label" "query-bodyless") do
      throw <| IO.userError s!"Included occurrence is missing from labels: {labels}"
    unless jsonNatField? stats "statements" == some 4 && jsonField? node "key" == some .null &&
        jsonField? node "facet" == some .null && jsonStringField? node "href" == row.bodyless.bind (·.href) &&
        (jsonField? status "validation").any (fun validation => jsonBoolField? validation "captured" == some true) do
      throw <| IO.userError s!"Included occurrence is missing from stats, node details, or captured status: {stats} {node} {status}"
    unless items.any (fun item => jsonStringField? item "label" == some "query-actionable" &&
        jsonStringField? item "nextStep" == some "implementation" &&
        jsonStringField? item "proofStatus" == some "no proof status") do
      throw <| IO.userError s!"Captured implementation is absent from the queue: {queue}"
    unless jsonStringField? backlog "asOf" == some "captured-build" &&
        jsonNatField? backlog "uncapturedNodeCount" == some 0 &&
        (jsonArrayField? backlog "entries").any (·.isEmpty) do
      throw <| IO.userError s!"An unmaterialized occurrence must not invent a policy obligation: {backlog}"
    unless jsonStringField? frontierBodyless "asOf" == some "captured-build" &&
        (jsonArrayField? frontierBodyless "nextActions").any (·.isEmpty) do
      throw <| IO.userError s!"A bodyless occurrence invented work: {frontierBodyless}"
    unless jsonStringField? compactActionable "label" == some "query-actionable" &&
        (jsonField? compactActionable "codeData").isNone &&
        (jsonField? compactActionable "group").isNone &&
        (jsonField? compactActionable "status" >>= (jsonStringField? · "actionableStage")) == some "implementation" &&
        (jsonField? actionableStatus "validation" >>= (jsonStringField? · "actionableStage")) == some "implementation" do
      throw <| IO.userError s!"Live node-compact disagreed with captured node: {compactActionable}"
    queues := queues.push queue
    let some nativeAction := manifest.frontier.actions.findSome? (fun row =>
      match row.action with
      | .finishNative key =>
        if key.subject.realization?.any (·.node == label "query-actionable") then some key else none
      | _ => none)
      | throw <| IO.userError "Generated site has no action for its pending implementation"
    let frontier := manifest.frontier
    unless frontier.requirements.any (fun row =>
        row.key == nativeAction && row.status == .pending && row.ordinaryNative) do
      throw <| IO.userError "Generated implementation action lacks a pending ordinary requirement"
    let withFrontier (replacement : Informal.Frontier.Snapshot) := { manifest with frontier := replacement }
    let withAssessment (update : Informal.Validation.NodeAssessment → Informal.Validation.NodeAssessment) :=
      { manifest with nodes := manifest.nodes.map fun current =>
        if current.label == label "query-actionable" then
          { current with assessment := current.assessment.map update }
        else current }
    let withAction (key : Informal.Realizations.RequirementKey) :
        Informal.Frontier.Snapshot := {
      frontier with
      requirements := frontier.requirements.push {
        key, prerequisites := #[], status := .pending, ordinaryNative := true }
      actions := frontier.actions.push { action := .finishNative key, anchors := key.subject.realization?.toArray } }
    let .declaration key object := nativeAction.subject
      | throw <| IO.userError "Expected a native declaration action"
    let retarget (node : Lean.Name) : Informal.Realizations.RequirementKey :=
      { nativeAction with subject := .declaration { key with node } object }
    let cli (command : List String → IO UInt32) (args : List String) :=
      IO.FS.withIsolatedStreams (command (["--site", site.toString] ++ args))
    let offsite := retarget (label "query-offsite-helper")
    writeRawManifestOnlySite site (toJson (withFrontier (withAction offsite)))
    let (checkOut, checkCode) ← cli VersoBlueprint.Vbp.Main.check []
    let (queueOut, queueCode) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
    let (statusOut, statusCode) ← cli VersoBlueprint.Vbp.Main.query ["status", "query-actionable"]
    unless checkCode == 0 && queueCode == 0 && statusCode == 0 &&
        (Json.parse queueOut).toOption == some queue &&
        (Json.parse statusOut).toOption == some actionableStatus do
      throw <| IO.userError s!"An off-site pending action changed the CLI results: {checkOut} {queueOut} {statusOut}"
    for (invalid, diagnostic) in #[
        (withFrontier { frontier with requirements := frontier.requirements.map fun req =>
          if req.key == nativeAction then { req with status := .complete } else req },
          "requires an existing pending requirement"),
        (withFrontier { frontier with requirements := frontier.requirements.filter (·.key != nativeAction) },
          "requires an existing pending requirement"),
        (withFrontier (withAction (retarget row.label)), "requires an unfinished native assessment"),
        (withAssessment (fun a => { a with implementation := none }),
          "requires an unfinished native assessment"),
        (withAssessment (fun a => { a with implementation := some .waiting }),
          "finishNative implementation action disagrees with the native assessment")] do
      writeRawManifestOnlySite site (toJson invalid)
      let (checkOut, checkCode) ← cli VersoBlueprint.Vbp.Main.check []
      let (queueOut, queueCode) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
      let (statusOut, statusCode) ← cli VersoBlueprint.Vbp.Main.query ["status", "query-actionable"]
      unless checkCode == 1 && queueCode == 1 && statusCode == 1 &&
          [checkOut, queueOut, statusOut].all (·.contains diagnostic) do
        throw <| IO.userError s!"CLI accepted inconsistent persisted work: {checkOut} {queueOut} {statusOut}"
    let reviewA : Informal.Realizations.RealizationKey := ⟨label "query-review", `ReviewA, `lean, `proof⟩
    let reviewB := { reviewA with origin := `ReviewB }
    let waiting := { reviewA with node := label "query-waiting" }
    unless #[reviewA, reviewB].all (fun owner =>
        frontier.actions.any fun row =>
          match row.action with
          | .finishNative key => key.subject.realization? == some owner
          | _ => false) &&
        frontier.requirements.any (fun req =>
          req.ordinaryNative && req.key.subject.realization? == some waiting && req.status == .blocked) &&
        (manifest.findNodeRow? "query-waiting").any (·.assessment.any (·.proof == some .waiting)) do
      throw <| IO.userError "Expected two actionable proofs and a separate waiting proof"
    let corrupted := { manifest with nodes := manifest.nodes.map fun (current : Informal.PreviewManifest.NodeRow) =>
      if current.label == row.label then { current with primaryKey := some "not-a-resource" } else current }
    writeRawManifestOnlySite site (toJson corrupted)
    let rejected ← try
      discard <| VersoBlueprint.Vbp.readManifestForSite site
      pure false
    catch _ => pure true
    unless rejected do
      throw <| IO.userError "Persisted row accepted both an occurrence and a purported resource key"
  unless queues[0]? == queues[1]? do
    throw <| IO.userError "Adding a graph changed the included nodes' next steps"

private def typedActions (result : Json) : IO (Array Informal.Frontier.Action) := do
  let some rows := jsonArrayField? result "nextActions"
    | throw <| IO.userError "Missing frontier actions"
  rows.mapM fun row => IO.ofExcept (row.getObjValAs? Informal.Frontier.Action "action")

private def frontierFixture (label : Name) (frontier : Informal.Frontier.Snapshot)
    (assessment : Option Informal.Validation.NodeAssessment := some {})
    (realizations : Informal.RealizationDisplay.Node := {}) : ManifestFile :=
  let occurrence : Informal.PreviewManifest.NodeOccurrenceMetadata := {
    label, title := label.toString }
  { nodes := #[{ label, bodyless := some occurrence, assessment, realizations }], frontier }

-- The live fixture covers ordinary native contracts, same-label editions,
-- authored alternatives, and unrendered imported dependencies.
def liveAuditNat : Nat := by sorry
@[blueprint "live-audit-blocked-impl" (proofUses := ["live-audit-gap"])]
def liveAuditBlockedImpl : Nat := by sorry
def liveAuditUncheckedBound : Nat := by sorry
@[blueprint "live-audit-mixed-blocked" (autoDeps := false) (proofUses := ["live-audit-gap"])]
def liveAuditMixedBlocked : Fin (liveAuditUncheckedBound + 1) := by sorry
theorem liveAuditMixedParent : True := trivial
@[blueprint "live-audit-type-hole"]
def liveAuditTypeHole : Fin ((sorry : Nat) + 1) := ⟨0, Nat.zero_lt_succ _⟩
def liveAuditLocalNat : Nat := by sorry
def liveAuditBadSpec : Prop := liveAuditNat = 0
def liveAuditDelegatedProp : Prop := by sorry
theorem liveAuditMixedAxis : liveAuditDelegatedProp := by sorry
theorem liveAuditGap : True := by sorry
theorem liveAuditVia : True := liveAuditGap
theorem liveAuditOffsiteComplete : True := trivial
theorem liveAuditOffsiteSorry : True := by sorry
theorem liveAuditOffsiteConsumer : True := liveAuditOffsiteComplete
theorem liveAuditDualAxisOffsite : True := trivial
def liveAuditStmtOnlyProp : Prop := True
def liveAuditAuthoredAltBeforeProp : Prop := True
def liveAuditAuthoredAltAfterProp : Prop := True
def liveAuditAuthoredAltBlockerProp : Prop := True
theorem liveAuditMissingConsumer : True := trivial

set_option verso.blueprint.project "QueryEditionA" in
/-- Markdown edition for the compact realization key. -/
@[blueprint "live-audit-editions"]
theorem liveAuditEditionA : True := trivial

set_option verso.blueprint.project "QueryEditionB" in
set_option doc.verso true in
/-- Verso edition for the compact realization key. -/
@[blueprint "live-audit-editions"]
theorem liveAuditEditionB : True := trivial

run_cmd Lean.Elab.Command.liftCoreM do
  let node := Name.mkSimple "live-audit-editions"
  let some _ ← Informal.Environment.contribute node { uses := #[{
    source := ⟨node, `QueryEditionA, `lean, `proof⟩
    target := .reachedBase ⟨Name.mkSimple "live-audit-cross-project-missing", `QueryEditionB, `lean⟩ .complete
  }] } | throwError "Could not register the cross-project dependency"

open Verso Genre Manual Informal in
#docs (Manual) liveAuditUnrenderedDoc "Unrendered chapter" :=
:::::::
:::theorem "live-audit-offsite-complete" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditOffsiteComplete")
Complete theorem registered outside the rendered site.
:::

:::theorem "live-audit-offsite-sorry" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditOffsiteSorry")
Unrendered theorem whose statement is complete while its proof uses sorry.
:::
:::::::

open Verso Genre Manual Informal in
#docs (Manual) liveAuditRenderedDoc "Rendered audit chapter" :=
:::::::
:::theorem "live-audit-editions"
The authored statement provides the default presentation for both editions.
:::

:::definition "live-audit-nat" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditNat")
Computational definition with a sorry body.
:::

:::definition "live-audit-blocked-impl"
This implementation needs the unfinished theorem below.
:::

:::definition "live-audit-mixed-blocked"
Statement with an admitted Lean dependency and an implementation with an unfinished proof use.
:::

:::theorem "live-audit-mixed-parent" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditMixedParent") (uses := "live-audit-mixed-blocked")
A node depending on the mixed definition.
:::

:::definition "live-audit-type-hole"
Computational definition with a direct hole in its type.
:::

:::theorem "live-audit-gap" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditGap")
Theorem with a direct sorry in its proof.
:::

:::theorem "live-audit-via" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditVia")
Theorem whose proof delegates to an incomplete Lean helper without a direct sorry.
:::

:::theorem "live-audit-inline-via"
Fenced theorem whose proof delegates to an incomplete Lean helper without a direct sorry.
:::

```lean "live-audit-inline-via"
theorem liveAuditInlineVia : True :=
  Verso.VersoBlueprintTests.Vbp.liveAuditGap
```

:::theorem "live-audit-inline-gap"
Fenced theorem with a direct sorry in its proof.
:::

```lean "live-audit-inline-gap"
theorem liveAuditInlineGap : True := by sorry
```

:::definition "live-audit-bad-spec" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditBadSpec")
Proposition definition depending on an incomplete computational definition.
:::

:::definition "live-audit-mixed-spec-impl" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditBadSpec, Verso.VersoBlueprintTests.Vbp.liveAuditLocalNat")
Node pairing a dependency-blocked proposition definition with a directly incomplete computational definition.
:::

:::theorem "live-audit-mixed-axis" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditMixedAxis")
Theorem whose statement depends on an admitted proposition while its proof body has a direct sorry.
:::

:::theorem "live-audit-offsite-consumer" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditOffsiteConsumer") (uses := "live-audit-offsite-complete")
Rendered theorem depending on an unrendered complete chapter theorem.
:::

:::theorem "live-audit-missing-consumer" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditMissingConsumer") (uses := "live-audit-genuinely-missing")
Rendered theorem depending on an unregistered label.
:::

:::theorem "live-audit-prose-offsite-sorry"
Prose-only theorem whose proof cites an unrendered sorry theorem.
:::

:::proof "live-audit-prose-offsite-sorry" (uses := "live-audit-offsite-sorry")
Uses the unrendered sorry theorem in prose.
:::

:::theorem "live-audit-dual-axis-offsite" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditDualAxisOffsite") (uses := "live-audit-offsite-sorry") (uses_origin := "automatic") (uses_intent := "regular")
Rendered theorem citing an unrendered sorry theorem on statement (automatic/regular, complete) and proof (manual/auxiliary, unfinished).
:::

:::proof "live-audit-dual-axis-offsite" (uses := "live-audit-offsite-sorry") (uses_origin := "manual") (uses_intent := "auxiliary")
Proof edge to the unrendered sorry theorem.
:::

:::theorem "live-audit-unresolved-proof-node" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditStmtOnlyProp") (uses := "live-audit-bad-spec")
Node with a blocked statement dependency and an unresolved proof attachment citing an unrendered sorry theorem.
:::

:::proof "live-audit-unresolved-proof-node" (lean := "MissingLiveProofAttachment") (uses := "live-audit-offsite-sorry")
Unresolved proof attachment citing the unrendered sorry theorem.
:::

:::theorem "live-audit-authored-alt-before" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditAuthoredAltBeforeProp") (uses := "live-audit-offsite-complete")
Node with a complete native statement dependency and a prose proof citing an unrendered sorry theorem (control before adding an authored Lean proof alternative).
:::

:::proof "live-audit-authored-alt-before" (uses := "live-audit-offsite-sorry")
Prose proof citing the unrendered sorry theorem.
:::

:::theorem "live-audit-authored-alt-after" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditAuthoredAltAfterProp") (uses := "live-audit-offsite-complete")
Node with a complete native statement dependency, a prose proof citing an unrendered sorry theorem, and an authored Lean proof alternative with no declarations or requirements.
:::

:::proof "live-audit-authored-alt-after" (uses := "live-audit-offsite-sorry")
Prose proof citing the unrendered sorry theorem.
:::

:::theorem "live-audit-prose-only-target"
Prose-only node used to test authored-alternative blocker isolation.
:::

:::theorem "live-audit-authored-alt-blocker" (lean := "Verso.VersoBlueprintTests.Vbp.liveAuditAuthoredAltBlockerProp") (uses := "live-audit-offsite-complete")
Fully resolved Prop definition with an authored Lean proof alternative over the same declaration citing a prose-only node on proof.
:::

:::proof "live-audit-authored-alt-blocker" (uses := "live-audit-prose-only-target")
Proof use owned only by the authored Lean proof alternative, not by the ordinary native statement model.
:::

:::theorem "live-audit-unresolved-plus-authored-proof" (lean := "MissingLiveStmtAttachment") (uses := "live-audit-offsite-complete")
Node whose ordinary attachment is unresolved while an authored Lean proof alternative supplies a declaration completeness requirement.
:::

:::proof "live-audit-unresolved-plus-authored-proof" (uses := "live-audit-offsite-sorry")
Proof use citing the unrendered sorry theorem.
:::
:::::::

run_cmd Lean.Elab.Command.liftCoreM do
  let node := Name.mkSimple "live-audit-dual-axis-offsite"
  let some _ ← Informal.Environment.contribute node { uses := #[{
    source := ⟨node, `blueprintFixtures, `lean, `proof⟩
    target := .bare (Name.mkSimple "live-audit-offsite-sorry") .complete
    intent := .auxiliary }] }
    | throwError "Could not register the native proof dependency"

run_cmd Lean.Elab.Command.liftCoreM do
  Informal.Realizations.Authoring.configureProject `blueprintFixtures
  let blockerObj : Informal.Realizations.ObjectKey :=
    ⟨.forSystem `lean `blueprintFixtures, "Verso.VersoBlueprintTests.Vbp.liveAuditAuthoredAltBlockerProp"⟩
  let blockerRealKey : Informal.Realizations.RealizationKey :=
    ⟨Name.mkSimple "live-audit-authored-alt-blocker", `authoredProofAlt, `lean, `proof⟩
  let unresolvedObj : Informal.Realizations.ObjectKey :=
    ⟨.forSystem `lean `blueprintFixtures, "MissingLiveStmtAttachment"⟩
  let unresolvedRealKey : Informal.Realizations.RealizationKey :=
    ⟨Name.mkSimple "live-audit-unresolved-plus-authored-proof", `authoredProofAlt, `lean, `proof⟩
  let unresolvedReqKey : Informal.Realizations.RequirementKey :=
    ⟨.declaration unresolvedRealKey unresolvedObj, `proof⟩
  Informal.Realizations.Authoring.stage `liveAuditAuthoredProofAlt {
    realizations := #[
      {
        key := ⟨Name.mkSimple "live-audit-authored-alt-after", `authoredProofAlt, `lean, `proof⟩
        context := .forSystem `lean `blueprintFixtures
        body := .planned
      },
      {
        key := blockerRealKey
        context := .forSystem `lean `blueprintFixtures

        body := .materialized #[{ object := blockerObj, projection := .implementation }] #[]
      },
      {
        key := unresolvedRealKey
        context := .forSystem `lean `blueprintFixtures

        body := .materialized #[{ object := unresolvedObj, projection := .implementation, required := #[unresolvedReqKey] }] #[]
      }
    ]
    requirements := #[
      {
        key := unresolvedReqKey
        expected := .check Informal.Validation.NativeLean.bodyValidator
        coverage := .dependencyClosure
      }
    ]
  }

open Verso Genre Manual in
#eval show IO Unit from do
  let site ← freshVbpFixtureRoot
  let config : Verso.Genre.Manual.RenderConfig := {
    destination := site, emitHtmlSingle := .no, features := {} }
  let (output, code) ← IO.FS.withIsolatedStreams <|
    Informal.PreviewManifest.blueprintMainWithPreviewData liveAuditRenderedDoc.toPart [] (by exact extension_impls%) (config := config)
  unless code == 0 do
    throw <| IO.userError s!"Could not generate live audit site: {output}"
  let manifest ← VersoBlueprint.Vbp.readManifestForSite site
  let query (args : List String) :=
    match executeQuery manifest args with
    | .ok json => pure json
    | .error error => throw (IO.userError error)
  let checkNative (label role : String) : IO Unit := do
    let result ← query ["frontier", label]
    let actions ← typedActions result
    unless actions.any (fun action => match action with
        | .finishNative req => (req.subject.realization?).any (fun key =>
            key.node == Name.mkSimple label && key.role.toString == role)
        | _ => false) do
      throw <| IO.userError s!"Missing exact native action for {label}/{role}: {result.compress}"
  checkNative "live-audit-nat" "implementation"
  checkNative "live-audit-gap" "proof"
  checkNative "live-audit-type-hole" "statement"
  let blocked ← query ["frontier", "live-audit-mixed-blocked"]
  let actions ← typedActions blocked
  unless actions.all (fun action => match action with
      | .finishNative req => (req.subject.realization?).all (fun key =>
          key.node != Name.mkSimple "live-audit-mixed-blocked" || key.role != `implementation)
      | _ => true) do
    throw <| IO.userError "The implementation was actionable while its own statement and proof dependency were unfinished"
  let missing ← query ["frontier", "live-audit-editions"]
  unless (jsonArrayField? missing "unresolvedPrerequisites").any (·.any (fun row =>
      jsonStringField? row "sourceOrigin" == some "QueryEditionA" &&
      jsonStringField? row "targetOrigin" == some "QueryEditionB" &&
      (jsonField? row "selection").isNone)) do
    throw <| IO.userError s!"Compact frontier lost origins or included raw selection for failed cross-edition use: {missing.compress}"
  let missingFull ← query ["frontier", "live-audit-editions", "--full"]
  unless (jsonArrayField? missingFull "unresolvedPrerequisites").any (·.any (fun row =>
      (jsonField? row "selection" >>= (jsonField? · "source") >>= (jsonStringField? · "origin")) ==
        some "QueryEditionA" &&
      (jsonField? row "selection" >>= (jsonField? · "authoredSelector") >>= (jsonField? · "reachedBase") >>=
        (jsonField? · "base") >>= (jsonStringField? · "origin")) == some "QueryEditionB")) do
    throw <| IO.userError s!"Full frontier lost the origins of a failed cross-edition use: {missingFull.compress}"
  unless missing.compress.utf8ByteSize < missingFull.compress.utf8ByteSize do
    throw <| IO.userError s!"Expected compact frontier ({missing.compress.utf8ByteSize}B) to be strictly smaller than --full ({missingFull.compress.utf8ByteSize}B)"
  let offsite ← query ["frontier", "live-audit-offsite-consumer"]
  unless (jsonArrayField? offsite "dependencies").any (·.any (fun row =>
      jsonStringField? row "label" == some "live-audit-offsite-complete" &&
      jsonBoolField? row "rendered" == some false)) do
    throw <| IO.userError s!"Frontier lost a captured, unrendered dependency: {offsite.compress}"
  let stats ← query ["stats"]
  unless jsonNatField? stats "capturedNodeCount" == some manifest.nodes.size &&
      (jsonNatField? stats "failedSelectionCount").any (· > 0) do
    throw <| IO.userError s!"Stats lost captured selection failures: {stats.compress}"

  let frontier := manifest.frontier
  let some proof := frontier.actions.findSome? (fun row =>
    match row.action with
    | .finishNative key =>
      if key.name == `proof && key.subject.realization?.any (·.node == label "live-audit-gap") then some key else none
    | _ => none)
    | throw <| IO.userError "Missing the proof action for the persisted validation control"
  let .declaration realization object := proof.subject
    | throw <| IO.userError "Expected a declaration proof requirement"
  let statement : Informal.Realizations.RequirementKey :=
    ⟨.declaration { realization with role := `statement } object, `statement⟩
  unless frontier.requirements.any (fun row =>
      row.key == proof && row.ordinaryNative && row.status == .pending && row.prerequisites.contains statement) &&
      frontier.requirements.any (fun row => row.key == statement && row.status == .complete) do
    throw <| IO.userError "Expected a pending ordinary proof with its completed statement prerequisite"
  let cli (command : List String → IO UInt32) (args : List String) :=
    IO.FS.withIsolatedStreams (command (["--site", site.toString] ++ args))
  let (out, code) ← cli VersoBlueprint.Vbp.Main.check []
  unless code == 0 do throw <| IO.userError s!"The unmodified proof fixture failed vbp check: {out}"
  let actions := frontier.actions.filter (·.action != .finishNative proof)
  writeRawManifestOnlySite site (toJson { manifest with frontier := { frontier with actions } })
  let (checkOut, checkCode) ← cli VersoBlueprint.Vbp.Main.check []
  let (queryOut, queryCode) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
  let diagnostic := "missing finishNative action for pending ordinary requirement"
  unless checkCode == 1 && queryCode == 1 && checkOut.contains diagnostic && queryOut.contains diagnostic do
    throw <| IO.userError s!"CLI accepted missing persisted proof work: {checkOut} {queryOut}"

-- Exercise real capture and report JSON through the compact CLI, while keeping
-- the external translation's completed verdict fixed across document formats.
#eval show IO Unit from do
  let node := label "public_wire"
  let key : Informal.Realizations.RealizationKey := ⟨node, `prose, `verso, `statement⟩
  let leanKey : Informal.Realizations.RealizationKey := ⟨node, `blueprintFixtures, `lean, `proof⟩
  let source (base format : Name) : Informal.SourceData.SourceSelection := {
    destination := ⟨⟨node, base, format⟩, some `statement⟩
    document := ⟨⟨(Informal.Realizations.expectedSystem? format).join, `P⟩, "fixture.txt"⟩
    source := .unavailable "Synthetic fixture has no source location"
    payload := .text "Same source bytes" }
  let raw (sources : Array Informal.SourceData.SourceSelection) : Informal.Realizations.Capture.Raw := {
    nodes := #[(node, { sources })], registered := ({} : NameSet).insert node
    facts := [], authored := #[], initialIssues := #[] }
  let capture (sources : Array Informal.SourceData.SourceSelection) :=
    Informal.Realizations.Assessment.evaluate (Informal.Realizations.Capture.plan (raw sources)) {}
  unless key.hasLosslessPublicWire &&
      (fromJson? (α := Informal.Realizations.RealizationKey) (toJson key)).toOption == some key &&
      ({ key with origin := Name.mkSimple "nested/base" }).hasLosslessPublicWire do
    throw <| IO.userError "Structured public realization keys must round-trip exactly"
  let slash := label "G/H"
  let slashSource := source key.origin `verso
  let slashSource := { slashSource with destination.realization.node := slash }
  let slashRaw := { (raw #[]) with
    nodes := #[(slash, { sources := #[slashSource] })]
    registered := ({} : NameSet).insert slash }
  let slashSnapshot ← IO.ofExcept <| (Informal.Realizations.Assessment.evaluate
    (Informal.Realizations.Capture.plan slashRaw) {}).mapError reprStr
  unless (slashSnapshot.registry.realization? { key with node := slash }).isSome do
    throw <| IO.userError "Capture must publish an unambiguous label containing a slash"

  let fixture : ManifestFile := { previews := #[{
    key := "informal:public_wire:statement", targetKind := .block, label := node,
    facet := .statement, title := "Public wire fixture", kind := some .theorem }] }
  let mut selections := #[]
  for format in #[`verso, `markdown, `tex, `rust] do
    let snapshot ← IO.ofExcept (capture #[source key.origin format] |>.mapError reprStr)
    let key : Informal.Realizations.RealizationKey := { key with format }
    let some selected := snapshot.registry.realization? key | throw <| IO.userError "Missing exact realization"
    selections := selections.push (key, selected.documents)
    let display := (Informal.RealizationDisplay.Index.build snapshot.registry).node node
    let links : Array Informal.RealizationDisplay.Link := #[{
      key := ⟨`P, `correspondence⟩, name := "correspondence", kind := "correspondence", standing := .complete
      source := #[{ key, node := node.toString, slug := "prose.statement" }]
      target := #[{ key := leanKey, system := some `lean, node := node.toString, slug := "lean.proof" }]
      hasCorrespondenceContract := true, correspondenceResult := some .complete }]
    let manifest := withNodeRows fixture (fun _ => some {})
    let manifest := { manifest with nodes := manifest.nodes.map fun row =>
      { row with realizations := { display with links } } }
    let result ← IO.ofExcept <| executeQuery manifest ["node-compact", "public_wire"]
    let correspondence? := jsonField? result "status" >>= (jsonField? · "proseCorrespondence")
    let verified? := correspondence? >>= (jsonBoolField? · "hasVerifiedCorrespondence")
    let prose := format == `verso || format == `markdown
    unless verified? == some prose &&
        (correspondence? >>= (jsonArrayField? · (if prose then "proseRealizations" else "otherRealizations"))).any
          (·.any (fun row => jsonStringField? row "address" == some key.address &&
            jsonArrayField? row "formats" == some #[toJson format])) do
      throw <| IO.userError s!"Incorrect CLI correspondence for {format}: {result}"
  let some (verso, versoDocs) := selections[0]? | throw <| IO.userError "Missing Verso selection"
  let some (markdown, markdownDocs) := selections[1]? | throw <| IO.userError "Missing Markdown selection"
  unless verso.format == `verso && markdown.format == `markdown && verso != markdown && versoDocs != markdownDocs do
    throw <| IO.userError "Registry selection must distinguish document identities by format"

  for format in #[`verso, `markdown, `docstring, `versodocstring] do
    let model : Informal.RealizationDisplay.Realization := {
      key := { key with format }
      slug := "prose.statement", project := "P", language := format.toString
      role := "statement", planned := true, standing := .stub }
    let manifest := withNodeRows fixture (fun _ => some {})
    let manifest := { manifest with nodes := manifest.nodes.map fun row =>
      { row with realizations := { realizations := #[model] } } }
    let result ← IO.ofExcept <| executeQuery manifest ["node-compact", "public_wire"]
    let correspondence? := jsonField? result "status" >>= (jsonField? · "proseCorrespondence")
    unless (correspondence? >>= (jsonArrayField? · "proseRealizations")).any (fun rows =>
        rows.size == 1 && rows.any (fun row => jsonArrayField? row "formats" == some #[toJson format])) &&
        (correspondence? >>= (jsonArrayField? · "otherRealizations")) == some #[] do
      throw <| IO.userError s!"An empty {format} realization must remain prose: {result}"

  let first := Name.mkSimple "foo.bar»"
  let second := Name.str (.mkSimple "foo") "bar»"
  let firstKey := { key with origin := first }
  let secondKey := { key with origin := second }
  unless firstKey != secondKey && firstKey.address == secondKey.address && toJson firstKey == toJson secondKey &&
      (!firstKey.hasLosslessPublicWire || !secondKey.hasLosslessPublicWire) do
    throw <| IO.userError "Invalid collision control"
  let .error issues := capture #[source first `verso, source second `verso]
    | throw <| IO.userError "Capture published colliding typed keys"
  unless issues.any (·.code == Informal.Realizations.DiagnosticCode.unsupportedPublicRealizationKey) &&
      issues.all (·.code == Informal.Realizations.DiagnosticCode.unsupportedPublicRealizationKey) do
    throw <| IO.userError s!"Wrong collision diagnostic: {repr issues}"

-- A structurally native Lean alternative is still outside ordinary native blockers.
#eval show IO Unit from do
  let node := label "authored_native_alternative"
  let key : Informal.Realizations.RealizationKey := ⟨node, `alternative, `lean, `proof⟩
  let context : Informal.Realizations.Context := ⟨some `lean, `P⟩
  let object : Informal.Realizations.ObjectKey := ⟨context, "Pkg.alternative"⟩
  let req : Informal.Validation.Requirement := {
    key := ⟨.declaration key object, `proof⟩
    expected := .check Informal.Validation.NativeLean.bodyValidator }
  let model : Informal.Realizations.Realization := {
    key, context
    body := .materialized #[{ object, required := #[req.key] }] #[] }
  let raw : Informal.Realizations.Capture.Raw := {
    nodes := #[(node, {})], registered := ({} : NameSet).insert node, facts := [], initialIssues := #[]
    authored := #[{
      provenance := { id := `alternative, moduleName := `Fixture, source := "fixture" }
      project := `P
      authored := { realizations := #[model], references := #[(object, none)], requirements := #[req] } }] }
  let snapshot ← IO.ofExcept <|
    (Informal.Realizations.Assessment.evaluate (Informal.Realizations.Capture.plan raw) {}).mapError reprStr
  let assessment := snapshot.assessmentFor node
  let frontier := snapshot.frontier
  let manifest := frontierFixture node frontier (some assessment)
  let result ← IO.ofExcept <| executeQuery manifest ["frontier", "authored_native_alternative"]
  let actions ← typedActions result
  unless actions.isEmpty && frontier.requirements.any (fun row => row.key == req.key) do
    throw <| IO.userError s!"Authored Lean alternative entered ordinary native work: {result}"

set_option doc.verso false in
/-- Supplemental notes for the off-site dependency fixture. -/
private theorem frontierNamedNotes : True := trivial

open Informal Informal.Realizations Lean.Elab.Command in
run_cmd liftTermElabM do
  let original ← getEnv
  try
    let root := label "visible_offsite_with_named_use"
    let target := label "live-audit-offsite-complete"
    let moduleName ← getMainModule
    let visible : SourceData.SourceSelection := {
      destination := ⟨⟨root, `blueprintFixtures, `verso⟩, some `statement⟩
      document := ⟨Context.prose `blueprintFixtures, "fixture"⟩
      source := .unavailable "Synthetic fixture has no physical source"
      payload := .prose { blocks := #[.para #[.text "A statement."]], sourceText := some "A statement." } }
    let hidden := { visible with
      destination.realization.origin := `notes
      destination.realization.format := `docstring
      document.context := Context.prose `OtherProject
      payload := .namedDocstring {
        consumerModule := moduleName, moduleName, canonical := ``frontierNamedNotes, package := none } }
    let use (origin format : Name) : AuthoredUse := {
      source := ⟨root, origin, format, `statement⟩, target := .bare target }
    let some _ ← Environment.contribute root {
      introduces := true, kind := some .lemma, sources := #[visible, hidden], uses := #[use `blueprintFixtures `verso, use `notes `docstring] }
      | throwError "Could not register the off-site dependency visibility fixture"
    let .ok snapshot ← Assessment.run | throwError "Could not capture the off-site visibility fixture"
    let assessment := snapshot.assessmentFor root
    let capturedFrontier := snapshot.frontier
    let uses := capturedFrontier.uses.filter (·.source.node == root)
    unless uses.size == 2 &&
        uses.any (fun row => row.defaultVisible && row.resolutionOutcome.diagnostic.isNone) &&
        uses.any (fun row => !row.defaultVisible && row.resolutionOutcome.diagnostic.isSome) do
      throwError "Expected complete visible and failing hidden uses in the captured frontier"
    let occurrence : PreviewManifest.NodeOccurrenceMetadata := {
      label := root, title := "Off-site visibility", statementUses := Graph.capturedUses snapshot root `statement }
    let manifest : ManifestFile := {
      nodes := #[{ label := root, bodyless := some occurrence, assessment := some assessment }]
      frontier := capturedFrontier }
    let .ok frontier := executeQuery manifest ["frontier", "visible_offsite_with_named_use"]
      | throwError "Could not query the off-site frontier"
    let .ok backlog := executeQuery manifest ["prose-backlog"]
      | throwError "Could not query the off-site backlog"
    unless (jsonArrayField? frontier "unresolvedPrerequisites").any Array.isEmpty &&
        (jsonArrayField? frontier "dependencies").any (·.any (fun row =>
          jsonStringField? row "label" == some "live-audit-offsite-complete")) &&
        jsonNatField? backlog "unresolvedReferenceCount" == some 0 do
      throwError "A hidden named-docstring use changed the visible off-site dependency"
  finally
    setEnv original

open Informal.Realizations Informal.Translations
    _root_.VersoBlueprintTests.BlueprintRealizations in
#eval show IO Unit from do
  let node := label "coverage_and_correspondence"
  let prose : RealizationKey := ⟨node, `P, `verso, `statement⟩
  let leanSource : RealizationKey := ⟨node, `P, `lean, `statement⟩
  let leanTarget : RealizationKey := ⟨node, `P, `lean, `proof⟩
  let relation : TranslationKey := ⟨`P, `formalize⟩
  let check : RequirementKey := ⟨.realization leanTarget, `checked⟩
  let review : RequirementKey := ⟨.translation relation, `review⟩
  let proseDoc : DocumentKey := ⟨Context.prose `P, "statement.verso"⟩
  let leanDoc : DocumentKey := ⟨Context.forSystem `lean `P, "proof.lean"⟩
  let definition : Translation := {
    key := relation, kind := .formalization, source := #[prose], target := #[leanTarget] }
  let input : Input := {
    nodes := #[contribution `wireNode { label := node, title := "Coverage and correspondence" }]
    documents := #[
      contribution `wireProse { key := proseDoc, format := `verso, text := "Statement of P" },
      contribution `wireProof { key := leanDoc, format := `lean, text := "Proof of P" }]
    realizations := #[
      contribution `proseModel { key := prose, context := proseDoc.context, body := .materialized #[] #[proseDoc] },
      contribution `leanSource { key := leanSource, context := leanDoc.context, body := .materialized #[] #[leanDoc] },
      contribution `leanTarget { key := leanTarget, context := leanDoc.context, body := .materialized #[] #[leanDoc], required := #[check] }]
    translations := #[contribution `relation definition]
    requirements := #[contribution `check { key := check, expected := .check `mock_target }] }
  let checked ← withMockEvidence input `targetPassed check
    (.check { validator := `mock_target, outcome := .passed })
  let addReview (input : Input) (key : RequirementKey) := { input with
    requirements := input.requirements.push (contribution `review {
      key, expected := .review `statement_correspondence `MockReviewer }) }
  let optional := addReview checked review
  let withReview (source : Array Endpoint) := { optional with
    translations := #[contribution `relation { definition with source, required := #[review] }] }
  let contextual ← withMockEvidence (withReview #[leanSource, ⟨prose, .context⟩])
    `contextualReview review mockReview
  let reviewed ← withMockEvidence (withReview #[prose]) `correspondenceReview review mockReview
  let claim : ClaimKey := ⟨relation, `alignment⟩
  let claimReview : RequirementKey := ⟨.claim claim, `review⟩
  let claimed ← withMockEvidence { checked with
    claims := #[contribution `claim { key := claim, interpretation := "Alignment of statements", required := #[claimReview] }]
    requirements := checked.requirements.push (contribution `claimReview {
      key := claimReview, expected := .review `statement_correspondence `MockReviewer }) }
    `claimApproval claimReview mockReview
  let coverageKey : TranslationKey := { relation with name := Name.mkSimple "foo.bar»" }
  let contextKey : TranslationKey := { relation with name := Name.str (.mkSimple "foo") "bar»" }
  expect "The typed translation keys collide only after public serialization"
    (coverageKey != contextKey && toJson coverageKey == toJson contextKey)
  let contextReview : RequirementKey := ⟨.translation contextKey, `review⟩
  let colliding := { checked with translations := #[
    contribution `coverageOnly { definition with key := coverageKey },
    contribution `reviewedContext {
      definition with key := contextKey, source := #[leanSource, ⟨prose, .context⟩], required := #[contextReview] }] }
  let colliding ← withMockEvidence (addReview colliding contextReview) `contextApproval contextReview mockReview
  expect "Colliding display names cannot redirect a frontier identity"
    ((Informal.Frontier.publicKeyIssues (← registry colliding)).any
      (·.code == DiagnosticCode.unsupportedPublicFrontierKey))
  let targetReview : RequirementKey := ⟨.realization leanTarget, `targetReview⟩
  let targetReviewedInput := { addReview checked targetReview with
    translations := #[contribution `relation { definition with required := #[targetReview] }] }
  let targetReviewed ← withMockEvidence targetReviewedInput `targetReviewApproval targetReview mockReview
  let editProse (candidate : Input) : Input := { candidate with
    documents := candidate.documents.map fun record =>
      if record.value.key == proseDoc then { record with value.text := "Updated statement of P" } else record }
  let targetReviewedAfterEdit := editProse targetReviewed
  let reviewedAfterEdit := editProse reviewed
  for (candidate, contracted, verified) in #[
      (checked, #[], false), (optional, #[], false), (contextual, #[relation], false),
      (targetReviewed, #[], false), (targetReviewedAfterEdit, #[], false),
      (reviewed, #[relation], true), (claimed, #[relation], true), (colliding, #[contextKey], false)] do
    let r ← registry candidate
    expect "Every formalization in the CLI control reports complete target coverage"
      (r.translations.size == candidate.translations.size &&
        r.translations.all (fun value => (r.coverageResult value.key).any (·.complete)))
    expect "Only the exact translation with a required review or attached claim has a contract"
      ((r.translations.filter r.hasCorrespondenceContract).map (·.key) == contracted)
    let occurrence : Informal.PreviewManifest.NodeOccurrenceMetadata := {
      label := node, title := "Coverage and correspondence" }
    let row : Informal.PreviewManifest.NodeRow := {
      label := node, bodyless := some occurrence
      assessment := some {}
      realizations := (Informal.RealizationDisplay.Index.build r).node node }
    let manifest : ManifestFile := { nodes := #[row] }
    let compact := VersoBlueprint.Vbp.Internal.nodeCompactJson manifest row occurrence none
    let correspondence := jsonField? compact "status" >>= (jsonField? · "proseCorrespondence")
    expect "Only semantic prose with an explicit contract counts as verified correspondence"
      (let correspondenceCount := if verified then 1 else 0
       (correspondence >>= (jsonBoolField? · "hasVerifiedCorrespondence")) == some verified &&
         (correspondence >>= (jsonArrayField? · "translations")).any (·.size == correspondenceCount) &&
         (correspondence >>= (jsonArrayField? · "otherTranslations")).any
           (·.size == candidate.translations.size - correspondenceCount))
  let editedRegistry ← registry reviewedAfterEdit
  expect "Editing prose stales a relation-owned correspondence review"
    ((editedRegistry.translations.filter editedRegistry.hasCorrespondenceContract).map (·.key) == #[relation] &&
      editedRegistry.standingFor (.translation relation) == .reviewOutOfDate)
  let editedOccurrence : Informal.PreviewManifest.NodeOccurrenceMetadata := {
    label := node, title := "Coverage and correspondence" }
  let editedRow : Informal.PreviewManifest.NodeRow := {
    label := node, bodyless := some editedOccurrence
    assessment := some {}
    realizations := (Informal.RealizationDisplay.Index.build editedRegistry).node node }
  let editedCompact := VersoBlueprint.Vbp.Internal.nodeCompactJson { nodes := #[editedRow] } editedRow editedOccurrence none
  let editedCorrespondence := jsonField? editedCompact "status" >>= (jsonField? · "proseCorrespondence")
  expect "Edited prose drops verified correspondence on a relation-owned review"
    ((editedCorrespondence >>= (jsonBoolField? · "hasVerifiedCorrespondence")) == some false &&
      (editedCorrespondence >>= (jsonArrayField? · "translations")).any (·.size == 1))

section TypedFrontier

open Informal Frontier Realizations Translations Validation
open _root_.VersoBlueprintTests.BlueprintRealizations

private def capturedDocument (key : RealizationKey) (system : Option Name) :
    Contribution Document × Contribution Realization :=
  let context : Context := ⟨system, key.origin⟩
  let document : DocumentKey := ⟨context, key.address⟩
  (contribution (.mkSimple ("document:" ++ key.address)) { key := document, format := key.format, text := "Content" },
   contribution (.mkSimple ("realization:" ++ key.address)) { key, context, body := .materialized #[] #[document] })

#eval show IO Unit from do
  let root := `root
  let helper := `offsiteHelper
  let prose : RealizationKey := ⟨root, `Exposition, `verso, `statement⟩
  let native (node origin : Name) : RealizationKey := ⟨node, origin, `lean, `statement⟩
  let (doc, model) := capturedDocument prose none
  let target₁ := native root `iris_v1
  let target₂ := native root `iris_v2
  let helper₁ := native helper `iris_v1
  let helper₂ := native helper `iris_v2
  let target (key : RealizationKey) : Contribution Translation :=
    contribution key.origin { key := ⟨key.origin, `policy⟩, kind := .formalization, source := #[prose], target := #[key] }
  let addChecked (input : Input) (key : RealizationKey) : IO Input := do
    let (doc, model) := capturedDocument key (some `lean)
    let req : RequirementKey := ⟨.realization key, `complete⟩
    withMockEvidence { input with
      documents := input.documents.push doc
      realizations := input.realizations.push { model with value.required := #[req] }
      requirements := input.requirements.push (contribution (key.origin ++ key.role ++ `requirement) {
        key := req, expected := .check `fixture }) }
      (key.origin ++ key.role ++ `observed) req (.check { validator := `fixture, outcome := .passed })
  let input : Input := {
    nodes := #[contribution root { label := root, title := "Root" },
      contribution helper { label := helper, title := "Unrendered helper" }]
    documents := #[doc], realizations := #[model], translations := #[target target₁, target target₂]
    vocab := ⟨#[⟨`iris_v1, `lean, #[]⟩, ⟨`iris_v2, `lean, #[]⟩]⟩ }
  let unresolvedCitation : UseEdge := {
    source := prose, authoredSelector := .bare helper, selectedTargets := #[{ prose with node := helper }]
    edgePurpose := .citation, origin := .manual, intent := .regular, defaultVisible := true
    resolutionOutcome := { diagnostic := some {
      code := DiagnosticCode.missingRealization
      subject := "helper prose"
      message := "No prose edition" } } }
  let owners : Std.HashMap TranslationKey Policies.Obligation :=
    .ofArray (#[target₁, target₂].map fun key =>
      (⟨key.origin, `policy⟩, ⟨.formalization, prose, key.base, .statement⟩))
  let check (input : Input) (expected : Array Action) (edges : Array UseEdge := #[unresolvedCitation])
      (owners : Std.HashMap TranslationKey Policies.Obligation := owners) : IO Snapshot := do
    let r ← registry input
    let roles := Policies.destinationRoles r.contributions.baseClassifications {} r.nodes r.realizations
    let frontier := Frontier.capture r edges {} owners roles
    let manifest := frontierFixture root frontier (realizations := (Informal.RealizationDisplay.Index.build r).node root)
    let roundTrip ← IO.ofExcept (fromJson? (α := ManifestFile) (toJson manifest))
    let result ← IO.ofExcept (executeQuery roundTrip ["frontier", "root"])
    expect s!"Readiness at exact policy destinations: {result.compress}"
      (canonical (← typedActions result) == canonical expected)
    return frontier
  let unavailable ← check input #[]
  expect "An off-site citation without evidence is explicitly unknown"
    ((unavailable.uses[0]?).any (fun row => row.citationChecks.size == 2 &&
      row.citationChecks.all (·.status == .unassessed)))
  let first ← addChecked input helper₁
  discard <| check first #[.createTarget target₁]
  let both ← addChecked first helper₂
  discard <| check both #[.createTarget target₁, .createTarget target₂]
  discard <| check both #[] (owners := {})
  let foreign : UseEdge := { unresolvedCitation with
    authoredSelector := .reachedBase { prose.base with node := helper, origin := `OtherEdition } .statement
    selectedTargets := #[] }
  let unknown ← check input #[] (edges := #[foreign])
  expect "Explicit off-site selectors are checked at each exact policy destination"
    (unknown.uses[0]!.citationChecks.size == 2 &&
      unknown.uses[0]!.citationChecks.all (·.status == .unassessed))
  let helperProse := { prose with node := helper }
  let (helperDoc, helperModel) := capturedDocument helperProse none
  let onsiteInput := { input with documents := input.documents.push helperDoc, realizations := input.realizations.push helperModel }
  let onsite ← check onsiteInput #[] (edges := #[{ unresolvedCitation with selectedTargets := #[helperProse] }])
  expect "A missing destination for an on-site citation is pending"
    (onsite.uses[0]!.citationChecks.size == 2 &&
      onsite.uses[0]!.citationChecks.all (·.status == .pending))
  let completeDemand := { unresolvedCitation with authoredSelector := .bare helper .complete }
  let proof₁ := { helper₁ with role := `proof }
  let classified := { first with baseClassifications := #[(helper₁.base, #[`statement, `proof])] }
  discard <| check classified #[] (edges := #[completeDemand])
  let withProof ← addChecked classified proof₁
  discard <| check withProof #[.createTarget target₁] (edges := #[completeDemand])
  let policy : TranslationPolicy := {
    kind := .formalization, sourceOrigin := prose.origin, sourceFormat := prose.format
    targetOrigin := target₁.origin, targetFormat := target₁.format }
  let withProse := { onsiteInput with
    nodes := onsiteInput.nodes.map fun record => { record with value.kind := .theorem }
    translations := #[] }
  let implementation := { helper₁ with role := `implementation }
  let partialInput ← addChecked (← addChecked withProse helper₁) implementation
  let (proofDocument, proofRealization) := capturedDocument proof₁ (some `lean)
  let full := { partialInput with
    documents := partialInput.documents.push proofDocument
    realizations := partialInput.realizations.push proofRealization
    baseClassifications := #[(helper₁.base, #[`statement, `implementation])] }
  for (candidate, materialized) in #[(partialInput, false), (full, true)] do
    let expanded ← IO.ofExcept ((Policies.expand candidate #[policy] {}).mapError reprStr)
    let r ← registry expanded.input
    let citation := { completeDemand with selectedTargets := #[helperProse], resolutionOutcome := {} }
    let frontier := Frontier.capture r #[citation] {} expanded.owners expanded.destinationRoles
    expect "Expansion and complete-demand citations agree about the missing or unassessed proof"
      ((r.realization? proof₁).isSome == materialized &&
        (!materialized || (r.resultFor (.realization proof₁)).status == .unassessed) &&
        (r.resultFor (.realization helper₁)).complete &&
        (r.resultFor (.realization implementation)).complete &&
        r.translations.any (·.target.any (·.realization == proof₁)) &&
        frontier.uses[0]!.citationChecks.any (fun check =>
          check.target == target₁ && check.status == .pending) &&
        !frontier.actions.any (·.action == .createTarget target₁))

  let proof : RealizationKey := { prose with role := `proof }
  let (proofDoc, proofModel) := capturedDocument proof none
  let targetProof : RealizationKey := { target₁ with role := `proof }
  let proofOwner : TranslationKey := ⟨target₁.origin, `proofPolicy⟩
  let proofRelation : Contribution Translation := contribution `proofPolicy {
    key := proofOwner, kind := .formalization, source := #[proof], target := #[targetProof] }
  let proofInput := { input with
    documents := input.documents.push proofDoc
    realizations := input.realizations.push proofModel, translations := #[proofRelation] }
  let proofOwners := ({} : Std.HashMap TranslationKey Policies.Obligation).insert proofOwner
    { kind := .formalization, source := proof, target := targetProof.base, slot := .proof }
  let failed ← check proofInput #[] (owners := proofOwners)
  expect "A proof policy still checks its statement citations"
    (failed.uses[0]!.citationChecks.any (·.target == targetProof))
  let coverageInput := { proofInput with translations := #[{ proofRelation with value.source := #[prose] }] }
  let coverageOwners := proofOwners.insert proofOwner
    { kind := .formalization, source := prose, target := targetProof.base, slot := .proofCoverage }
  let failed ← check coverageInput #[] (owners := coverageOwners)
  expect "Proof coverage also checks the statement citations" (failed.uses[0]!.citationChecks.size == 1)

#eval show IO Unit from do
  let relationInput := { fixture with translations := fixture.translations.map fun record =>
    { record with value := { record.value with
      kind := .formalization, source := #[informalKey], target := #[leanProofKey] } } }
  let containsReview (input : Input) (code : String) : IO Bool := do
    let r ← registry input
    let result ← IO.ofExcept <| executeQuery (frontierFixture informalKey.node (Frontier.capture r #[] {} {} {}))
      ["frontier", informalKey.node.toString]
    return (r.coverageResult translationKey).any (·.status == .pending) &&
      (r.localResult reviewKey).diagnostics.any (·.code == code) &&
      (← typedActions result).contains (.reviewCorrespondence translationKey reviewKey)
  expect "Missing review is actionable while formalization coverage is still pending"
    (← containsReview relationInput DiagnosticCode.noCurrentReview)
  let select (id : Name) := contribution id { requirement := reviewKey, judgment := some id : ReviewSelection }
  expect "An unavailable selected judgment is actionable"
    (← containsReview { relationInput with reviewSelections := #[select `unknown] } DiagnosticCode.missingCurrentReview)
  expect "Conflicting selections are actionable"
    (← containsReview { relationInput with reviewSelections := #[select `one, select `two] }
      DiagnosticCode.conflictingReviewSelections)
  let approved ← withMockEvidence relationInput `approved reviewKey mockReview
  let edited := { approved with documents := approved.documents.map fun row =>
    if row.value.key == proseDoc then { row with value.text := "Revised exposition" } else row }
  expect "Stale correspondence is actionable independently of coverage"
    (← containsReview edited DiagnosticCode.staleContent)
  let checkParity (input : Input) : IO Unit := do
    let r ← registry input
    expect "Review standing is complete exactly when local suitability is complete"
      ((r.reviewStandingFor reviewKey == .complete) == (r.localResult reviewKey).complete)
  expect "The selected current approval passes the review parity control"
    ((← registry approved).localResult reviewKey).complete
  for input in #[relationInput, approved, edited] do
    checkParity input
  let .review judgment := mockReview | throw <| IO.userError "Expected the review fixture"
  for observation in #[{ judgment with outcome := .failed },
      { judgment with outcome := .unavailable }, { judgment with reviewer := `AnotherReviewer }] do
    let input ← withMockEvidence relationInput `judgment reviewKey (.review observation)
    checkParity input
  let blank := { approved with documents := approved.documents.map fun row =>
    if row.value.key == proseDoc then { row with value.text := "" } else row }
  let descriptorless := { approved with
    bindingInputs := approved.bindingInputs.filter (·.value.name != NativeLean.sourceContext) }
  for input in #[blank, descriptorless] do
    checkParity input
    let r ← registry input
    let snapshot := Frontier.capture r #[] {} {} {}
    expect "Unavailable exact review inputs suppress the action"
      ((r.requirementAvailabilityFor reviewKey).any (! ·.isEmpty) &&
        !snapshot.actions.any (·.action == .reviewCorrespondence translationKey reviewKey))

#eval show IO Unit from do
  let root := `mixed
  let base : RealizationBase := ⟨root, `holistic_pkg, `lean⟩
  let other : RealizationBase := { base with origin := `orig_pkg }
  let proof := base.keyFor `proof
  let statement := base.keyFor `statement
  let original := other.keyFor `proof
  let prose : RealizationKey := ⟨root, `Exposition, `verso, `statement⟩
  let (doc, proseModel) := capturedDocument prose none
  let context := Context.forSystem `lean `P
  let a : ObjectKey := ⟨context, "a"⟩
  let b : ObjectKey := ⟨context, "b"⟩
  let c : ObjectKey := ⟨context, "c"⟩
  let check (key : RealizationKey) (object : ObjectKey) : RequirementKey := ⟨.declaration key object, key.role⟩
  let aProof := check proof a
  let bProof := check proof b
  let aType := check statement a
  let bType := check statement b
  let cProof := check original c
  let model (key : RealizationKey) (objects : Array ObjectKey) : Contribution Realization :=
    contribution (.mkSimple key.address) {
      key, context, body := .materialized (objects.map fun object => {
        object, projection := if key.role == `statement then .statement else .implementation
        required := #[check key object] }) #[] }
  let contract (key : RequirementKey) (deps : Array RequirementKey) : Contribution Requirement :=
    let validator := if key.name == `statement then NativeLean.statementValidator else NativeLean.bodyValidator
    contribution (.mkSimple (toJson key).compress) {
      key, expected := .check validator, coverage := .dependencyClosure, prerequisites := deps }
  let formal : Contribution Translation := contribution `formal {
    key := ⟨`P, `formal⟩, kind := .formalization, source := #[prose], target := #[proof] }
  let informal : Contribution Translation := contribution `informal {
    key := ⟨`P, `informal⟩, kind := .informalization, source := #[proof], target := #[prose] }
  let input : Input := {
    nodes := #[contribution root { label := root, title := "Mixed bucket" }]
    documents := #[doc]
    objects := #[a, b, c].map (fun object => contribution (.mkSimple object.native)
      { key := object, resolution := .resolved })
    realizations := #[proseModel, model proof #[a, b], model statement #[a, b], model original #[c]]
    translations := #[formal, informal]
    requirements := #[contract aProof #[aType, cProof], contract bProof #[bType],
      contract aType #[], contract bType #[], contract cProof #[]] }
  let ordinary := #[aProof, bProof, aType, bType, cProof].foldl (·.insert ·) ({} : Std.HashSet RequirementKey)
  let run (input : Input) : IO (Snapshot × Json) := do
    let r ← registry input
    let data := Frontier.capture r #[] ordinary {} {}
    let display := (Informal.RealizationDisplay.Index.build r).node root
    let result ← IO.ofExcept (executeQuery (frontierFixture root data (realizations := display)) ["frontier", "mixed", "--full"])
    return (data, result)
  let (acyclic, result) ← run input
  expect "Reciprocal translations and a cross-origin use create no validation cycle"
    ((jsonArrayField? result "cycles").any Array.isEmpty &&
      (jsonArrayField? result "relations").any (·.size == 2))
  let actions := acyclic.actions.map (·.action)
  expect "An unfinished type blocks its own body, and leaves each statement actionable"
    (!actions.contains (.finishNative aProof) && !actions.contains (.finishNative bProof) &&
      actions.contains (.finishNative aType) && actions.contains (.finishNative bType))
  let nativeObservation (validator : Name) (object : ObjectKey) (outcome : Outcome) : Observation :=
    .check { validator, declaration := some object, outcome, coverage := .dependencyClosure }
  let ready ← withMockEvidence input `typePassed bType (nativeObservation NativeLean.statementValidator b .passed)
  let (data, _) ← run ready
  expect "A pending body with closure-complete prerequisites is actionable"
    (data.actions.any (·.action == .finishNative bProof))
  let unavailable ← withMockEvidence ready `unavailableBody bProof (nativeObservation NativeLean.bodyValidator b .unavailable)
  let (data, _) ← run unavailable
  expect "A provider-unavailable body is blocked even with closure-complete prerequisites"
    (!data.actions.any (·.action == .finishNative bProof) && data.requirements.any (fun row =>
      row.key == bProof && row.status == .blocked))
  let cyclic := { input with requirements := input.requirements.map fun record =>
    if record.value.key == cProof then { record with value.prerequisites := #[aProof] } else record }
  let (_, result) ← run cyclic
  expect "SCCs retain the exact requirements across editions and exclude the declaration sibling"
    ((jsonArrayField? result "cycles").any (fun cycles => cycles.size == 1 &&
      (cycles[0]?.bind (jsonField? · "requirements")) == some (toJson (canonical #[aProof, cProof]))))

@[blueprint "frontier-complete-parent" (docstring := false)]
theorem frontierCompleteParent : True := trivial

open Verso Genre Manual Informal in
#docs (Manual) frontierControlDoc "Policy frontier controls" :=
:::::::
:::theorem "frontier-complete-parent" (uses := "frontier-helper")
This fully checked theorem cites a helper.
:::
:::definition "frontier-helper"
The cited helper still needs a Lean account.
:::
:::::::

open Lean Elab Command in
set_option verso.blueprint.policies "[{\"kind\":\"formalization\",\"sourceOrigin\":\"blueprintFixtures\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"blueprintFixtures\",\"targetFormat\":\"lean\"}]" in
run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not capture typed policy control"
  let root := label "frontier-complete-parent"
  let helper : RealizationKey := ⟨label "frontier-helper", `blueprintFixtures, `lean, `statement⟩
  let assessment := snapshot.assessmentFor root
  let manifest := frontierFixture root snapshot.frontier (some assessment)
    ((Informal.RealizationDisplay.Index.build snapshot.registry).node root)
  let result ← IO.ofExcept (executeQuery manifest ["frontier", "frontier-complete-parent"])
  let actions ← typedActions result
  unless assessment.isComplete && (Graph.statusesForAssessment assessment none).1 == .formalized &&
      (Graph.statusesForAssessment assessment none).2 == .formalizedWithAncestors &&
      actions.contains (.createTarget helper) do
    throwError "A complete native heading must not hide a cited helper's policy work: {result.compress}"

@[blueprint "frontier-demand-helper" (docstring := false)]
theorem frontierDemandHelper : True := by sorry

open Verso Genre Manual Informal in
#docs (Manual) frontierDemandDoc "Citation demand and site membership" :=
:::::::
:::theorem "frontier-demand-helper"
This helper has a checked statement and an unfinished proof.
:::
:::theorem "frontier-demand-parent"
Formalizing this statement requires the helper.
:::
:::::::

open Lean Elab Command in
set_option verso.blueprint.policies "[{\"kind\":\"formalization\",\"sourceOrigin\":\"blueprintFixtures\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"blueprintFixtures\",\"targetFormat\":\"lean\"}]" in
run_cmd liftTermElabM do
  let before ← getEnv
  let parent := label "frontier-demand-parent"
  let helper := label "frontier-demand-helper"
  let source : RealizationKey := ⟨parent, `blueprintFixtures, `verso, `statement⟩
  let parentStatement := { source with format := `lean }
  let helperStatement := { parentStatement with node := helper }
  let helperProof := { helperStatement with role := `proof }
  let object := ⟨Context.forSystem `lean `blueprintFixtures, (``frontierDemandHelper).toString⟩
  let proofCheck : RequirementKey := ⟨.declaration helperProof object, `proof⟩
  try
    for demands in #[#[UseDemand.statement], #[.complete], #[.statement, .complete], #[.complete, .statement]] do
      setEnv before
      let uses : Array AuthoredUse := demands.map fun demand => { source, target := .bare helper demand }
      let some _ ← Environment.contribute parent { uses } | throwError "Could not register the citations"
      let .ok snapshot ← Assessment.run | throwError "Could not capture the citation fixture"
      let frontier := snapshot.frontier
      let #[edge] := frontier.uses.filter (·.source == source) | throwError "Expected one coalesced citation"
      let expected := if demands.contains .complete then UseDemand.complete else .statement
      unless edge.authoredSelector.demand == expected &&
          (snapshot.registry.resultFor (.realization helperStatement)).complete &&
          (snapshot.registry.resultForRequirement proofCheck).status == .pending &&
          (frontier.actions.any (·.action == .createTarget parentStatement)) == (expected == .statement) do
        throwError "Equal-authority coalescing changed the completion demand or offered premature work"

      let display := Informal.RealizationDisplay.Index.build snapshot.registry
      let row (node : Name) := (frontierFixture node frontier (some (snapshot.assessmentFor node))
        (display.node node)).nodes[0]!
      let query (nodes : Array PreviewManifest.NodeRow) : IO Json := do
        let manifest : ManifestFile := { nodes, frontier }
        let decoded ← IO.ofExcept (fromJson? (α := ManifestFile) (toJson manifest))
        IO.ofExcept (executeQuery decoded ["frontier", "frontier-demand-parent"])
      -- An exact query must follow captured citations through policy targets even
      -- when the helper has no rendered row.
      let queryGoals := VersoBlueprint.Vbp.Navigation.prepare { nodes := #[row parent], frontier }
      unless (queryGoals.directUses? source).any (fun uses =>
          uses.size == 1 && (uses[0]?.map (·.citationChecks)) == some edge.citationChecks) do
        throwError "Direct uses lost the captured citation checks"
      let some paths := queryGoals.reachableActions? source | throwError "Missing the authored parent"
      unless paths.any (fun route => route.action == .finishNative proofCheck &&
          route.path.any (·.edgePurpose == .policy)) do
        throwError "Exact navigation lost the helper proof through the policy"
      if expected == .statement then
        let some targets := queryGoals.reachableActions? parentStatement | throwError "Missing the requested statement"
        unless targets.any (fun route => route.action == .createTarget parentStatement && route.path.isEmpty) do
          throwError "A direct creation target must have an empty navigation path"
      let offsite ← query #[row parent]
      let onsite ← query #[row parent, row helper]
      let proofAction (reply : Json) := (jsonArrayField? reply "nextActions").bind fun actions =>
        actions.find? (fun row => (row.getObjValAs? Action "action").toOption == some (.finishNative proofCheck))
      let some action := proofAction offsite | throwError "The off-site helper lost its pending proof action"
      unless proofAction onsite == some action &&
          (jsonArrayField? action "path").any (·.any (jsonStringField? · "edgePurpose" == some "policy")) do
        throwError "Rendering the helper changed its exact frontier action or path"
  finally
    setEnv before

-- A review outside the selected obligations stays discoverable even when
-- every selected request has been met.
#eval show IO Unit from do
  let input ← withMockEvidence fixture `nativeProof proofKey mockProof
  let input ← withMockEvidence input `claimReview reviewKey mockReview
  let snapshot : Assessment.Snapshot := { registry := ← registry input, uses := #[] }
  let query := VersoBlueprint.Vbp.Navigation.prepare { frontier := snapshot.frontier }
  let some routes := query.reachableActions? leanKey | throw (IO.userError "Missing the Lean endpoint")
  expect "An optional review remains reachable on a complete blueprint"
    (snapshot.completionIndex.progress.blueprint.complete && snapshot.registry.actionable.isEmpty &&
      routes.map (·.action) == #[.reviewCorrespondence translationKey relationReviewKey])

-- An unwritten proof can already be a prerequisite of a correspondence.
-- Reaching its requirement must expose creation without inventing a realization.
private def requestedProposition : Prop := True

open Lean Elab Command in
set_option verso.blueprint.policies "[]" in
run_cmd liftTermElabM do
  let before ← getEnv
  try
    let a : RealizationKey := ⟨label "frontier-demand-parent", `blueprintFixtures, `verso, `statement⟩
    let b : RealizationKey := { a with node := label "frontier-demand-helper" }
    let proof := { a with format := `lean, role := `proof }
    let demand : RequirementKey := ⟨.realization proof, `expectedProof⟩
    let link : TranslationKey := ⟨`blueprintFixtures, `dependentReview⟩
    let review : RequirementKey := ⟨.translation link, `faithful⟩
    Authoring.configureProject `blueprintFixtures
    Authoring.expectNative `requestedProof a.node ``requestedProposition
    let .ok baseline ← Assessment.run | throwError "Could not assess the proof request"
    Authoring.stage `dependentReview {
      translations := #[{ key := link, kind := .correspondence, source := #[a], target := #[b], required := #[review] }]
      requirements := #[{ key := review, expected := .review `fidelity `Alice, prerequisites := #[demand] }] }
    let .ok snapshot ← Assessment.run | throwError "Could not assess the dependent review"
    let some counts := baseline.completionIndex.byNode[b.node]? | throwError "Missing helper obligations"
    unless snapshot.completionIndex.byNode[b.node]? == some counts do
      throwError "The correspondence changed the helper's own obligations"
    unless snapshot.registry.reviewStandingFor review == .awaitingReview &&
        snapshot.frontier.requirements.any (fun row =>
          row.key == review && row.status == .blocked && row.prerequisites == #[demand]) do
      throwError "The review awaits evidence locally but depends on the missing proof"
    let manifest := frontierFixture b.node snapshot.frontier (some (snapshot.assessmentFor b.node))
      ((Informal.RealizationDisplay.Index.build snapshot.registry).node b.node)
    let some routes := (VersoBlueprint.Vbp.Navigation.prepare manifest).reachableActions? b
      | throwError "Missing the review endpoint"
    let cli ← IO.ofExcept (executeQuery manifest ["frontier", "frontier-demand-helper"])
    let actions ← typedActions cli
    let reviewAction := Action.reviewCorrespondence link review
    unless routes.any (fun r => r.action == reviewAction && r.reviewAnchor? == some b) &&
        actions.contains reviewAction do
      throwError "A blocked review must remain reachable from its endpoint"
    unless (snapshot.registry.realization? proof).isNone &&
        routes.any (fun r => r.action == .createTarget proof &&
          r.path.map (·.target) == #[.requirement review, .requirement demand]) &&
        actions.contains (.createTarget proof) do
      throwError "Navigation lost a proof requested through a review prerequisite"
  finally
    setEnv before

@[blueprint "frontier-native-only-theorem" (docstring := false)]
theorem frontierNativeOnlyTheorem : True := by sorry

@[blueprint "frontier-native-only-definition" (docstring := false)]
def frontierNativeOnlyDefinition : Nat := by sorry

open Verso Genre Manual Informal in
#docs (Manual) frontierNativeOnlyDoc "Native-only citation destinations" :=
:::::::
:::theorem "frontier-native-only-parent"
This statement cites a helper with Lean code only.
:::
:::::::

open Lean Elab Command in
set_option verso.blueprint.policies "[{\"kind\":\"formalization\",\"sourceOrigin\":\"blueprintFixtures\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"blueprintFixtures\",\"targetFormat\":\"lean\"}]" in
run_cmd liftTermElabM do
  let before ← getEnv
  let parent := label "frontier-native-only-parent"
  let source : RealizationKey := ⟨parent, `blueprintFixtures, `verso, `statement⟩
  let parentStatement := { source with format := `lean }
  let cases : Array (String × Name × Name × UseDemand) := #[
    ("frontier-native-only-theorem", ``frontierNativeOnlyTheorem, `proof, .complete),
    ("frontier-native-only-definition", ``frontierNativeOnlyDefinition, `implementation, .statement),
    ("frontier-native-only-definition", ``frontierNativeOnlyDefinition, `implementation, .complete),
    ("frontier-native-only-theorem", ``frontierNativeOnlyTheorem, `proof, .statement)]
  try
    for (helperName, declaration, role, demand) in cases do
      setEnv before
      let helper := label helperName
      let helperStatement := { parentStatement with node := helper }
      let helperBody := { helperStatement with role }
      let object : ObjectKey := ⟨Context.forSystem `lean `blueprintFixtures, declaration.toString⟩
      let requirement : RequirementKey := ⟨.declaration helperBody object, role⟩
      let some _ ← Environment.contribute parent { uses := #[{ source, target := .bare helper demand }] }
        | throwError "Could not register the native-only citation"
      let .ok snapshot ← Assessment.run | throwError "Could not capture the native-only citation"
      let frontier := snapshot.frontier
      let #[edge] := frontier.uses.filter (·.source == source) | throwError "Expected one native-only citation"
      let some check := edge.citationChecks.find? (·.target == parentStatement)
        | throwError "Expected an exact check for the parent statement's policy destination"
      let blocked := role == `implementation || demand == .complete
      unless edge.selectedTargets == #[helperStatement] &&
          !frontier.relations.any (·.source.any (·.node == helper)) &&
          (snapshot.registry.resultForRequirement requirement).status == .pending &&
          check.status == (if blocked then .pending else .complete) &&
          check.outstanding == (if blocked then #[helperBody] else #[]) do
        throwError "Wrong capture for {helperName} with demand {repr demand}: {repr check}"
      let display := Informal.RealizationDisplay.Index.build snapshot.registry
      let row (node : Name) := (frontierFixture node frontier (some (snapshot.assessmentFor node))
        (display.node node)).nodes[0]!
      for nodes in #[#[row parent], #[row parent, row helper]] do
        let manifest : ManifestFile := { nodes, frontier }
        let decoded ← IO.ofExcept (fromJson? (α := ManifestFile) (toJson manifest))
        let reply ← IO.ofExcept (executeQuery decoded ["frontier", "frontier-native-only-parent"])
        let replyFull ← IO.ofExcept (executeQuery decoded ["frontier", "frontier-native-only-parent", "--full"])
        let actions ← typedActions reply
        unless actions.contains (.createTarget parentStatement) == !blocked &&
            actions.contains (.finishNative requirement) == blocked do
          throwError "Wrong actions for {helperName} with demand {repr demand}: {reply.compress}"
        if blocked then
          let compactAction := (jsonArrayField? reply "nextActions").bind fun rows =>
            rows.find? (fun row => (row.getObjValAs? Action "action").toOption == some (.finishNative requirement))
          let some #[compactPolicyStep, compactValidationStep] := compactAction.bind (jsonArrayField? · "path")
            | throwError "Expected compact policy and validation steps to the pending native action"
          unless jsonStringField? compactPolicyStep "edgePurpose" == some "policy" &&
              (jsonField? compactPolicyStep "to") == some (Json.arr #[
                Json.str "r", toJson helperBody.node, toJson helperBody.origin,
                toJson helperBody.format, toJson helperBody.role]) &&
              jsonStringField? compactValidationStep "edgePurpose" == some "validation" &&
              (jsonField? compactValidationStep "to") == some (Json.arr #[
                Json.str "req", Json.str "d",
                Json.arr #[toJson helperBody.node, toJson helperBody.origin,
                  toJson helperBody.format, toJson helperBody.role],
                Json.arr #[toJson object.context.system, toJson object.context.project, Json.str object.native],
                toJson requirement.name]) do
            throwError "The compact native-only action lost its policy or validation path"
          let action := (jsonArrayField? replyFull "nextActions").bind fun rows =>
            rows.find? (fun row => (row.getObjValAs? Action "action").toOption == some (.finishNative requirement))
          let some #[policyStep, validationStep] := action.bind (jsonArrayField? · "path")
            | throwError "Expected a policy step and a validation step to the pending native action in --full"
          let endpoint (step : Json) (side vertex : String) :=
            jsonField? step side >>= (jsonField? · vertex) >>= (jsonField? · "key")
          unless jsonStringField? policyStep "edgePurpose" == some "policy" &&
              endpoint policyStep "source" "realization" == some (toJson source) &&
              endpoint policyStep "target" "realization" == some (toJson helperBody) &&
              jsonStringField? validationStep "edgePurpose" == some "validation" &&
              endpoint validationStep "source" "realization" == some (toJson helperBody) &&
              endpoint validationStep "target" "requirement" == some (toJson requirement) do
            throwError "The native-only action lost its typed policy or validation path in --full"
          let backlog ← IO.ofExcept (executeQuery decoded ["prose-backlog"])
          let backlogFull ← IO.ofExcept (executeQuery decoded ["prose-backlog", "--full"])
          let compactEntry := (jsonArrayField? backlog "entries").bind (·[0]?)
          let fullEntry := (jsonArrayField? backlogFull "entries").bind (·[0]?)
          let compactCand := compactEntry >>= (jsonArrayField? · "targetCandidates") >>= (·[0]?)
          let fullCand := fullEntry >>= (jsonArrayField? · "targetCandidates") >>= (·[0]?)
          unless compactEntry.any (fun e =>
              (jsonField? e "key").isNone && (jsonField? e "href").isNone &&
              (jsonField? e "leanCodePreviewKeys").isNone && (jsonField? e "owner").isNone) &&
              fullEntry.any (fun e => (jsonField? e "key").isSome && (jsonField? e "leanCodePreviewKeys").isSome) &&
              compactCand.any (fun c =>
                (jsonArrayField? c "target").any (·.size == 4) &&
                jsonNatField? c "pendingCount" == some 1 &&
                jsonNatField? c "unassessedCount" == some 0 &&
                (jsonArrayField? c "outstanding").any (·.size == 1) &&
                (jsonField? c "citations").isNone) &&
              fullCand.any (fun c =>
                (jsonField? c "target" >>= (jsonStringField? · "node")).isSome &&
                (jsonArrayField? c "citations").any (·.size == 1)) &&
              backlog.compress.utf8ByteSize < backlogFull.compress.utf8ByteSize do
            throwError "Compact prose-backlog did not summarize entry and pending citations cleanly vs --full"
  finally
    setEnv before

open Lean Elab Command in
set_option verso.blueprint.policies "[]" in
run_cmd liftTermElabM do
  let before ← getEnv
  try
    Authoring.configureProject `blueprintFixtures
    let node := label "frontier-complete-parent"
    let statement : RealizationKey := ⟨node, `blueprintFixtures, `lean, `statement⟩
    let object := ⟨Context.forSystem `lean `blueprintFixtures, (``frontierCompleteParent).toString⟩
    let optionalAudit : RequirementKey := ⟨.declaration statement object, `optionalAudit⟩
    Authoring.stage `frontierOptionalAudit {
      requirements := #[{ key := optionalAudit, expected := .check NativeLean.statementValidator
                          coverage := .dependencyClosure }] }
    let .ok snapshot ← Assessment.run | throwError "Could not capture the optional native audit"
    let frontier := snapshot.frontier
    unless (snapshot.assessmentFor node).isComplete &&
        frontier.requirements.any (fun row => row.key == optionalAudit && row.status == .pending && !row.ordinaryNative) &&
        !frontier.actions.any (·.action == .finishNative optionalAudit) do
      throwError "An unattached authored audit appeared as ordinary native work"
  finally
    setEnv before

#eval show IO Unit from do
  let source : RealizationKey := ⟨`reviewRoot, `P, `verso, `statement⟩
  let target : RealizationKey := { source with node := `reviewPeer, origin := `ReaderEdition }
  let helper : RealizationKey := ⟨`reviewHelper, `P, `lean, `statement⟩
  let (sourceDocument, sourceModel) := capturedDocument source none
  let (targetDocument, targetModel) := capturedDocument target none
  let context := Context.forSystem `lean `P
  let object : ObjectKey := ⟨context, "reviewHelper"⟩
  let native : RequirementKey := ⟨.declaration helper object, `statement⟩
  let link : TranslationKey := ⟨`P, `reviewBridge⟩
  let claim : ClaimKey := ⟨link, `alignment⟩
  let helperModel : Contribution Realization := contribution `bridgeHelper {
    key := helper, context
    body := .materialized #[{ object, projection := .statement, required := #[native] }] #[] }
  for subject in #[Subject.translation link, .claim claim] do
    let review : RequirementKey := ⟨subject, `review⟩
    let input : Input := {
      nodes := #[source.node, target.node, helper.node].map (fun label => contribution label { label, title := label.toString })
      documents := #[sourceDocument, targetDocument]
      objects := #[contribution `bridgeObject { key := object, resolution := .resolved }]
      realizations := #[sourceModel, targetModel, helperModel]
      translations := #[contribution `bridge {
        key := link, kind := .correspondence, source := #[source], target := #[target]
        required := if subject == .translation link then #[review] else #[] }]
      claims := if subject == .claim claim then #[contribution `bridgeClaim {
        key := claim, interpretation := "Alignment", required := #[review] }] else #[]
      requirements := #[contribution `bridgeNative {
        key := native, expected := .check NativeLean.statementValidator, coverage := .dependencyClosure },
        contribution `bridgeReview { key := review, expected := .review `alignment `Reviewer
                                     prerequisites := #[native] }] }
    let r ← registry input
    let frontier := Frontier.capture r #[] (({} : Std.HashSet RequirementKey).insert native) {} {}
    let manifest := frontierFixture source.node frontier (realizations := (Informal.RealizationDisplay.Index.build r).node source.node)
    let decoded ← IO.ofExcept (fromJson? (α := ManifestFile) (toJson manifest))
    let reply ← IO.ofExcept (executeQuery decoded ["frontier", "reviewRoot"])
    let replyFull ← IO.ofExcept (executeQuery decoded ["frontier", "reviewRoot", "--full"])
    let actionFull := (jsonArrayField? replyFull "nextActions").bind fun rows =>
      rows.find? (fun row => (row.getObjValAs? Action "action").toOption == some (.finishNative native))
    let dependencyFull := (jsonArrayField? replyFull "dependencies").bind fun rows =>
      rows.find? (jsonStringField? · "label" == some "reviewHelper")
    let realization (key : RealizationKey) := Json.mkObj [("realization", Json.mkObj [("key", toJson key)])]
    let requirement (key : RequirementKey) := Json.mkObj [("requirement", Json.mkObj [("key", toJson key)])]
    let step (source target : Json) (purpose : String) := Json.mkObj [
      ("source", source), ("target", target), ("edgePurpose", toJson purpose)]
    let path := #[step (realization source) (requirement review) "relation",
      step (requirement review) (requirement native) "validation"]
    expect "A translation or claim review preserves the full path to its helper under --full"
      ((actionFull.bind (jsonArrayField? · "path")) == some path &&
        (dependencyFull.bind (jsonArrayField? · "path")) == some path)
    let actionCompact := (jsonArrayField? reply "nextActions").bind fun rows =>
      rows.find? (fun row => (row.getObjValAs? Action "action").toOption == some (.finishNative native))
    let depCompact := (jsonArrayField? reply "dependencies").bind fun rows =>
      rows.find? (jsonStringField? · "label" == some "reviewHelper")
    expect "Default compact frontier keeps edgePurpose hops and via/depth tree links without raw PathStep wrappers"
      ((actionCompact.bind (jsonArrayField? · "path")).any (fun steps =>
          steps.size == 2 &&
          (steps[0]?.bind (jsonStringField? · "edgePurpose")) == some "relation" &&
          (steps[1]?.bind (jsonStringField? · "edgePurpose")) == some "validation" &&
          (steps[0]?.bind (jsonField? · "source")).isNone) &&
        depCompact.any (fun row =>
          jsonNatField? row "depth" == some 2 &&
          jsonStringField? row "edgePurpose" == some "validation" &&
          (jsonArrayField? row "via").isSome &&
          (jsonField? row "path").isNone) &&
        reply.compress.utf8ByteSize < replyFull.compress.utf8ByteSize)

#eval show IO Unit from do
  let source : RealizationKey := ⟨`reverseRoot, `P, `lean, `statement⟩
  let target : RealizationKey := ⟨source.node, `Notes, `verso, source.role⟩
  let (document, model) := capturedDocument source (some `lean)
  let input : Input := {
    nodes := #[contribution `reverseRoot { label := source.node, title := "Reverse policy" }]
    documents := #[document], realizations := #[model] }
  let reverse : TranslationPolicy := {
    kind := .informalization, sourceOrigin := source.origin, sourceFormat := source.format
    targetOrigin := target.origin, targetFormat := target.format }
  let expanded ← IO.ofExcept ((Policies.expand input #[reverse] {}).mapError reprStr)
  let r ← registry expanded.input
  let frontier := Frontier.capture r #[] {} expanded.owners expanded.destinationRoles
  let manifest := frontierFixture source.node frontier (some { statement := some .complete })
    ((Informal.RealizationDisplay.Index.build r).node source.node)
  let result ← IO.ofExcept (executeQuery manifest ["frontier", "reverseRoot"])
  let backlog ← IO.ofExcept (executeQuery manifest ["prose-backlog"])
  let stats ← IO.ofExcept (executeQuery manifest ["stats"])
  expect "Reverse policy work belongs to the general frontier"
    ((← typedActions result) == #[.createTarget target])
  expect "Formalization backlog and census both exclude reverse policy work"
    (jsonArrayField? backlog "entries" == some #[] && jsonNatField? backlog "readyCount" == some 0 &&
      jsonNatField? stats "readyProseCount" == jsonNatField? backlog "readyCount")

#eval show IO Unit from do
  let leafNode : Name := Name.mkSimple "lemma.inner"
  let rootNode : Name := `backlogBlockedRoot
  let missingNode : Name := `backlogMissingOffsite
  let leafProse : RealizationKey := ⟨leafNode, `P, `verso, `statement⟩
  let rootProse : RealizationKey := ⟨rootNode, `P, `verso, `statement⟩
  let (leafDoc, leafModel) := capturedDocument leafProse none
  let (rootDoc, rootModel) := capturedDocument rootProse none
  let input : Input := {
    nodes := #[
      contribution `leafNode { label := leafNode, title := "Ready leaf" },
      contribution `rootNode { label := rootNode, title := "Blocked root" }]
    documents := #[leafDoc, rootDoc]
    realizations := #[leafModel, rootModel] }
  let edges : Array UseEdge := #[
    { source := rootProse, authoredSelector := .bare leafNode .complete
      selectedTargets := #[leafProse], edgePurpose := .citation
      origin := .manual, intent := .regular, defaultVisible := true
      resolutionOutcome := {} },
    { source := rootProse, authoredSelector := .bare missingNode .complete
      selectedTargets := #[], edgePurpose := .citation
      origin := .manual, intent := .regular, defaultVisible := true
      resolutionOutcome := { diagnostic := some {
        code := DiagnosticCode.missingRealization
        subject := "backlogMissingOffsite"
        message := "No realization on site" } } }]
  let policy : TranslationPolicy := {
    kind := .formalization, sourceOrigin := `P, sourceFormat := `verso
    targetOrigin := `P, targetFormat := `lean }
  let expanded ← IO.ofExcept ((Policies.expand input #[policy] {}).mapError reprStr)
  let r ← registry expanded.input
  let frontier := Frontier.capture r edges {} expanded.owners expanded.destinationRoles
  let display := Informal.RealizationDisplay.Index.build r
  let mkRow (node : Name) : Informal.PreviewManifest.NodeRow := {
    label := node
    bodyless := some { label := node, title := Informal.PreviewManifest.labelString node }
    assessment := some {}
    realizations := display.node node }
  let manifest : ManifestFile := { nodes := #[mkRow leafNode, mkRow rootNode], frontier }
  let full ← IO.ofExcept (executeQuery manifest ["prose-backlog"])
  let ready ← IO.ofExcept (executeQuery manifest ["prose-backlog", "--ready-only"])
  let readyFull ← IO.ofExcept (executeQuery manifest ["prose-backlog", "--ready-only", "--full"])
  let fullReady ← IO.ofExcept (executeQuery manifest ["prose-backlog", "--full", "--ready-only"])
  let stats ← IO.ofExcept (executeQuery manifest ["stats"])
  let readyTargets : Array Json :=
    ((jsonArrayField? full "entries").getD #[]).flatMap fun row =>
      if jsonStringField? row "label" == some "lemma.inner" then
        ((jsonArrayField? row "targetCandidates").getD #[]).filterMap (jsonField? · "target")
      else #[]
  let blockedOutstanding : Array Json :=
    ((jsonArrayField? full "entries").getD #[]).flatMap fun row =>
      if jsonStringField? row "label" == some "backlogBlockedRoot" then
        ((jsonArrayField? row "targetCandidates").getD #[]).flatMap fun c =>
          (jsonArrayField? c "outstanding").getD #[]
      else #[]
  expect "Full prose-backlog reports ready and blocked entries plus unresolved references"
    (jsonBoolField? full "readyOnly" == some false &&
      jsonNatField? full "totalCount" == some 2 &&
      jsonNatField? full "readyCount" == some 1 &&
      jsonNatField? full "unresolvedReferenceCount" == some 1 &&
      (jsonArrayField? full "entries").any (·.size == 2) &&
      (jsonArrayField? full "unresolvedReferences").any (·.size == 1) &&
      !readyTargets.isEmpty &&
      !blockedOutstanding.isEmpty &&
      readyTargets.all (blockedOutstanding.contains ·) &&
      readyTargets.contains (Json.arr #[Json.str "«lemma.inner»", Json.str "P", Json.str "lean", Json.str "statement"]) &&
      jsonNatField? stats "readyProseCount" == some 1 &&
      jsonNatField? stats "unresolvedReferenceCount" == some 1)
  expect "prose-backlog --ready-only filters entries to ready items and omits unresolvedReferences while preserving site counts"
    (jsonBoolField? ready "readyOnly" == some true &&
      jsonNatField? ready "totalCount" == some 2 &&
      jsonNatField? ready "readyCount" == some 1 &&
      jsonNatField? ready "unresolvedReferenceCount" == some 1 &&
      (jsonArrayField? ready "entries").any (fun rows =>
        rows.size == 1 &&
        rows.all (fun row =>
          jsonStringField? row "label" == some "lemma.inner" &&
          jsonBoolField? row "readyForFormalization" == some true &&
          (jsonField? row "key").isNone &&
          (jsonField? row "owner").isNone &&
          (jsonArrayField? row "targetCandidates").any (fun cands =>
            cands.any (fun c => jsonBoolField? c "readyToCreate" == some true) &&
            cands.all (fun c => (jsonArrayField? c "target").any (·.size == 4))))) &&
      jsonArrayField? ready "unresolvedReferences" == some #[])
  expect "prose-backlog --ready-only and --full compose identically in either flag order"
    (readyFull == fullReady &&
      jsonBoolField? readyFull "readyOnly" == some true &&
      jsonArrayField? readyFull "unresolvedReferences" == some #[] &&
      (jsonArrayField? readyFull "entries").any (fun rows =>
        rows.size == 1 &&
        rows.all (fun row =>
          (jsonField? row "key").isSome &&
          (jsonArrayField? row "targetCandidates").any (fun cands =>
            cands.any (fun c => jsonBoolField? c "readyToCreate" == some true) &&
            cands.all (fun c => (jsonField? c "citations").isSome)))) &&
      ready.compress.utf8ByteSize < readyFull.compress.utf8ByteSize)


-- `frontier` and `prose-backlog` report mutual, self and cross-role prose-citation deadlocks,
-- reach native work through a prose citation, and mark exact creation targets.
#eval show IO Unit from do
  let policy : TranslationPolicy := {
    kind := .formalization, sourceOrigin := `P, sourceFormat := `verso
    targetOrigin := `P, targetFormat := `lean }
  let mkCite (src : RealizationKey) (dst : Name) (dstKey : RealizationKey)
      (demand : UseDemand := .complete) : UseEdge := {
    source := src, authoredSelector := .bare dst demand
    selectedTargets := #[dstKey], edgePurpose := .citation
    origin := .manual, intent := .regular, defaultVisible := true
    resolutionOutcome := {} }
  let buildFixture (nodeSpecs : Array (Name × String)) (edges : Array UseEdge)
      (kind : Informal.Data.NodeKind := .definition) : IO (ManifestFile × Snapshot) := do
    let mut nodes := #[]
    let mut docs := #[]
    let mut models := #[]
    for (n, title) in nodeSpecs do
      nodes := nodes.push (contribution n { label := n, title, kind })
      let (doc, model) := capturedDocument ⟨n, `P, `verso, `statement⟩ none
      docs := docs.push doc
      models := models.push model
    let input : Input := { nodes, documents := docs, realizations := models }
    let expanded ← IO.ofExcept ((Policies.expand input #[policy] {}).mapError reprStr)
    let r ← registry expanded.input
    let frontier := Frontier.capture r edges {} expanded.owners expanded.destinationRoles
    let display := Informal.RealizationDisplay.Index.build r
    let manifest : ManifestFile := {
      nodes := nodeSpecs.map fun (n, title) => {
        label := n
        bodyless := some { label := n, title }
        assessment := some {}
        realizations := display.node n }
      frontier }
    return (manifest, frontier)
  -- 1. Mutual 2-node prose-citation deadlock (`cycleA <-> cycleB`).
  let a := `proseCycleA
  let b := `proseCycleB
  let aProse : RealizationKey := ⟨a, `P, `verso, `statement⟩
  let bProse : RealizationKey := ⟨b, `P, `verso, `statement⟩
  let aLean : RealizationKey := ⟨a, `P, `lean, `statement⟩
  let bLean : RealizationKey := ⟨b, `P, `lean, `statement⟩
  let (mutualManifest, _) ← buildFixture #[(a, "Cycle A"), (b, "Cycle B")] #[
    mkCite aProse b bProse, mkCite bProse a aProse]
  let mutualFrontierJson ← IO.ofExcept (executeQuery mutualManifest ["frontier", "proseCycleA"])
  let mutualBacklog ← IO.ofExcept (executeQuery mutualManifest ["prose-backlog"])
  expect "Mutual prose-citation deadlock reports one citation cycle on aLean/bLean"
    ((jsonArrayField? mutualFrontierJson "cycles").any (fun cs => cs.size == 1 &&
        (cs[0]?.bind (jsonField? · "realizations")) == some (toJson (canonical #[aLean, bLean])) &&
        (cs[0]?.bind (jsonArrayField? · "requirements")) == some #[]))
  expect "Mutual prose-citation deadlock marks unresolved prerequisites policy-citation-cycle"
    ((jsonArrayField? mutualFrontierJson "unresolvedPrerequisites").any (fun rows =>
        !rows.isEmpty && rows.all (fun row => jsonStringField? row "reason" == some "policy-citation-cycle" &&
          jsonBoolField? row "blocksRoot" == some true)))
  expect "Mutual prose-citation deadlock has no ready nextActions"
    ((jsonArrayField? mutualFrontierJson "nextActions") == some #[])
  expect "Mutual prose-citation deadlock reports cyclicCount=2, readyCount=0, inCycle=true in prose-backlog"
    (jsonNatField? mutualBacklog "cyclicCount" == some 2 &&
      jsonNatField? mutualBacklog "readyCount" == some 0 &&
      (jsonArrayField? mutualBacklog "entries").any (fun rows =>
        rows.size == 2 && rows.all (fun row => jsonBoolField? row "inCycle" == some true)))
  expect "Mutual prose-citation deadlock holds each exact target and marks it in a cycle"
    ((jsonArrayField? mutualBacklog "entries").any (fun rows => rows.all (fun row =>
      (jsonArrayField? row "targetCandidates").any (fun cands => cands.size == 1 && cands.all (fun c =>
        jsonBoolField? c "readyToCreate" == some false && jsonBoolField? c "inCycle" == some true)))))
  -- 2. Self-citing prose node (`selfCite -> selfCite`).
  let s := `proseSelfCycle
  let sProse : RealizationKey := ⟨s, `P, `verso, `statement⟩
  let sLean : RealizationKey := ⟨s, `P, `lean, `statement⟩
  let (selfManifest, _) ← buildFixture #[(s, "Self Cycle")] #[mkCite sProse s sProse]
  let selfFrontierJson ← IO.ofExcept (executeQuery selfManifest ["frontier", "proseSelfCycle"])
  expect "Self-citing prose node reports a singleton citation cycle"
    ((jsonArrayField? selfFrontierJson "cycles").any (fun cs => cs.size == 1 &&
        (cs[0]?.bind (jsonField? · "realizations")) == some (toJson #[sLean])))
  -- 3. Ready prose-only node offers its exact target in `prose-backlog` and as a `frontier` action.
  let rNode := `proseReadyForWhy
  let (readyManifest, _) ← buildFixture #[(rNode, "Ready Prose")] #[]
  let rLean : RealizationKey := ⟨rNode, `P, `lean, `statement⟩
  let readyFrontierJson ← IO.ofExcept (executeQuery readyManifest ["frontier", "proseReadyForWhy"])
  let readyBacklog ← IO.ofExcept (executeQuery readyManifest ["prose-backlog"])
  expect "prose-backlog offers the ready policy target of a prose-only node"
    ((jsonArrayField? readyBacklog "entries").any (fun rows => rows.size == 1 && rows.all (fun row =>
      (jsonArrayField? row "targetCandidates").any (fun cands => cands.size == 1 && cands.all (fun c =>
        jsonBoolField? c "readyToCreate" == some true && (jsonField? c "inCycle").isNone)))) &&
      (jsonArrayField? readyFrontierJson "nextActions").any (fun rows => rows.size == 1 &&
        rows.all (fun row => jsonField? row "action" == some (toJson (Action.createTarget rLean)))))
  -- 4. A prose citation to materialized Lean reaches its ready native check. This is a path
  --    to native work: requirements block only through requirements, so no mixed cycle exists.
  let proseUser := `mixedProseUser
  let leanDep := `mixedLeanDep
  let puProse : RealizationKey := ⟨proseUser, `P, `verso, `statement⟩
  let puLean : RealizationKey := ⟨proseUser, `P, `lean, `statement⟩
  let ldLean : RealizationKey := ⟨leanDep, `P, `lean, `statement⟩
  let ldObj : ObjectKey := ⟨Context.forSystem `lean `P, "Mixed.dep"⟩
  let ldReq : RequirementKey := ⟨.declaration ldLean ldObj, `statement⟩
  let (puDoc, puModel) := capturedDocument puProse none
  let ldModel : Contribution Realization := contribution `mixedLeanDepModel {
    key := ldLean, context := ldObj.context
    body := .materialized #[{ object := ldObj, projection := .statement, required := #[ldReq] }] #[] }
  let mixedInput : Input := {
    nodes := #[
      contribution proseUser { label := proseUser, title := "Prose user" },
      contribution leanDep { label := leanDep, title := "Lean dep" }]
    documents := #[puDoc]
    objects := #[contribution `mixedLeanDepObj { key := ldObj, resolution := .resolved }]
    realizations := #[puModel, ldModel]
    requirements := #[contribution `mixedLeanDepReq {
      key := ldReq, expected := .check NativeLean.statementValidator
      coverage := .dependencyClosure, prerequisites := #[] }] }
  let mixedExpanded ← IO.ofExcept ((Policies.expand mixedInput #[policy] {}).mapError reprStr)
  let mixedReg ← registry mixedExpanded.input
  let mixedEdges := #[mkCite puProse leanDep ldLean .statement]
  let mixedFrontier := Frontier.capture mixedReg mixedEdges (({} : Std.HashSet RequirementKey).insert ldReq)
    mixedExpanded.owners mixedExpanded.destinationRoles
  let mixedDisplay := Informal.RealizationDisplay.Index.build mixedReg
  let mixedManifest : ManifestFile := {
    nodes := #[
      { label := proseUser, bodyless := some { label := proseUser, title := "Prose user" }, assessment := some {}, realizations := mixedDisplay.node proseUser },
      { label := leanDep, bodyless := some { label := leanDep, title := "Lean dep" }, assessment := some {}, realizations := mixedDisplay.node leanDep }]
    frontier := mixedFrontier }
  let mixedFrontierJson ← IO.ofExcept (executeQuery mixedManifest ["frontier", "mixedProseUser", "--full"])
  expect "A prose citation to unfinished Lean reaches the ready native action, held by the root's own target"
    ((jsonArrayField? mixedFrontierJson "nextActions").any (fun rows => rows.any fun row =>
        jsonField? row "action" == some (toJson (Action.finishNative ldReq)) &&
          (jsonArrayField? row "path").any (!·.isEmpty)) &&
      (jsonArrayField? mixedFrontierJson "unresolvedPrerequisites").any (fun rows => rows.any fun row =>
        jsonStringField? row "label" == some "mixedLeanDep" && jsonBoolField? row "blocksRoot" == some true) &&
      (jsonArrayField? mixedFrontierJson "cycles") == some #[] &&
      puLean.node == proseUser)
  -- 5. 3-node cross-role prose-citation cycle (`crossA.stmt -> crossB` complete, `crossB.lean.statement` complete,
  --    `crossB.proof -> crossC`, `crossC.stmt -> crossA`): `frontier` and `prose-backlog` agree.
  let crossA := `crossCycleA
  let crossB := `crossCycleB
  let crossC := `crossCycleC
  let crossAProse : RealizationKey := ⟨crossA, `P, `verso, `statement⟩
  let crossBProseStmt : RealizationKey := ⟨crossB, `P, `verso, `statement⟩
  let crossBProseProof : RealizationKey := ⟨crossB, `P, `verso, `proof⟩
  let crossCProse : RealizationKey := ⟨crossC, `P, `verso, `statement⟩
  let crossALean : RealizationKey := ⟨crossA, `P, `lean, `statement⟩
  let crossBLeanStmt : RealizationKey := ⟨crossB, `P, `lean, `statement⟩
  let crossBLeanProof : RealizationKey := ⟨crossB, `P, `lean, `proof⟩
  let crossCLean : RealizationKey := ⟨crossC, `P, `lean, `statement⟩
  let (caDoc, caModel) := capturedDocument crossAProse none
  let (cbStmtDoc, cbStmtModel) := capturedDocument crossBProseStmt none
  let (cbProofDoc, cbProofModel) := capturedDocument crossBProseProof none
  let (ccDoc, ccModel) := capturedDocument crossCProse none
  let (cbLeanDoc, cbLeanModel) := capturedDocument crossBLeanStmt (some `lean)
  let cbLeanReq : RequirementKey := ⟨.realization crossBLeanStmt, `complete⟩
  let crossInput ← withMockEvidence {
    nodes := #[
      contribution crossA { label := crossA, title := "Cross A", kind := .definition },
      contribution crossB { label := crossB, title := "Cross B", kind := .theorem },
      contribution crossC { label := crossC, title := "Cross C", kind := .definition }]
    documents := #[caDoc, cbStmtDoc, cbProofDoc, ccDoc, cbLeanDoc]
    realizations := #[caModel, cbStmtModel, cbProofModel, ccModel, { cbLeanModel with value.required := #[cbLeanReq] }]
    requirements := #[contribution `crossBLeanStmtReq { key := cbLeanReq, expected := .check `fixture }] }
    `crossBLeanStmtObs cbLeanReq (.check { validator := `fixture, outcome := .passed })
  let crossExpanded ← IO.ofExcept ((Policies.expand crossInput #[policy] {}).mapError reprStr)
  let crossReg ← registry crossExpanded.input
  let crossEdges := #[
    mkCite crossAProse crossB crossBProseStmt .complete,
    mkCite crossBProseProof crossC crossCProse .statement,
    mkCite crossCProse crossA crossAProse .statement]
  let crossFrontier := Frontier.capture crossReg crossEdges {} crossExpanded.owners crossExpanded.destinationRoles
  let crossDisplay := Informal.RealizationDisplay.Index.build crossReg
  let crossManifest : ManifestFile := {
    nodes := #[
      { label := crossA, bodyless := some { label := crossA, title := "Cross A" }, assessment := some {}, realizations := crossDisplay.node crossA },
      { label := crossB, bodyless := some { label := crossB, title := "Cross B" }, assessment := some {}, realizations := crossDisplay.node crossB },
      { label := crossC, bodyless := some { label := crossC, title := "Cross C" }, assessment := some {}, realizations := crossDisplay.node crossC }]
    frontier := crossFrontier }
  let crossFrontierJson ← IO.ofExcept (executeQuery crossManifest ["frontier", "crossCycleA"])
  let crossBacklog ← IO.ofExcept (executeQuery crossManifest ["prose-backlog"])
  let expectedCrossCycle := canonical #[crossALean, crossBLeanProof, crossCLean]
  let crossBacklogEntries := (jsonArrayField? crossBacklog "entries").getD #[]
  let crossBStatementInCycle := crossBacklogEntries.any fun row =>
    (jsonArrayField? row "targetCandidates").any fun cands => cands.any fun c =>
      jsonField? c "target" == some (Json.arr #[toJson crossB, toJson `P, toJson `lean, toJson `statement]) &&
        (jsonField? c "inCycle").isSome
  expect "3-node cross-role prose-citation cycle is detected identically by frontier and prose-backlog"
    ((jsonArrayField? crossFrontierJson "cycles").any (fun cs => cs.size == 1 &&
        (cs[0]?.bind (jsonField? · "realizations")) == some (toJson expectedCrossCycle)) &&
      -- `cyclicCount` counts nodes: crossB is cyclic through its proof target, not its formalized statement.
      jsonNatField? crossBacklog "cyclicCount" == some 3 && !crossBStatementInCycle &&
      !expectedCrossCycle.contains crossBLeanStmt)
  -- 6. Multi-target `why-not-complete` reports per-target `readyForFormalization` (statement ready, proof blocked).
  let splitThm := `splitTargetThm
  let splitDep := `splitTargetDep
  let stProseStmt : RealizationKey := ⟨splitThm, `P, `verso, `statement⟩
  let stProseProof : RealizationKey := ⟨splitThm, `P, `verso, `proof⟩
  let sdProseStmt : RealizationKey := ⟨splitDep, `P, `verso, `statement⟩
  let stLeanStmt : RealizationKey := ⟨splitThm, `P, `lean, `statement⟩
  let stLeanProof : RealizationKey := ⟨splitThm, `P, `lean, `proof⟩
  let (stsDoc, stsModel) := capturedDocument stProseStmt none
  let (stpDoc, stpModel) := capturedDocument stProseProof none
  let (sdDoc, sdModel) := capturedDocument sdProseStmt none
  let splitInput : Input := {
    nodes := #[
      contribution splitThm { label := splitThm, title := "Split Theorem", kind := .theorem },
      contribution splitDep { label := splitDep, title := "Split Dep", kind := .definition }]
    documents := #[stsDoc, stpDoc, sdDoc]
    realizations := #[stsModel, stpModel, sdModel] }
  let splitExpanded ← IO.ofExcept ((Policies.expand splitInput #[policy] {}).mapError reprStr)
  let splitReg ← registry splitExpanded.input
  let splitFrontier := Frontier.capture splitReg #[mkCite stProseProof splitDep sdProseStmt .statement] {}
    splitExpanded.owners splitExpanded.destinationRoles
  let splitDisplay := Informal.RealizationDisplay.Index.build splitReg
  let splitManifest : ManifestFile := {
    nodes := #[
      { label := splitThm, bodyless := some { label := splitThm, title := "Split Theorem" }, assessment := some {}, realizations := splitDisplay.node splitThm },
      { label := splitDep, bodyless := some { label := splitDep, title := "Split Dep" }, assessment := some {}, realizations := splitDisplay.node splitDep }]
    frontier := splitFrontier }
  let splitBacklog ← IO.ofExcept (executeQuery splitManifest ["prose-backlog"])
  let compactKeyJson (k : RealizationKey) : Json :=
    Json.arr #[toJson k.node, toJson k.origin, toJson k.format, toJson k.role]
  let splitCandidates := ((jsonArrayField? splitBacklog "entries").getD #[]).flatMap fun row =>
    if jsonStringField? row "label" == some "splitTargetThm" then
      (jsonArrayField? row "targetCandidates").getD #[] else #[]
  expect "prose-backlog marks the statement target ready and the blocked proof target held on the same theorem"
    (splitCandidates.size == 2 &&
      splitCandidates.any (fun c => jsonField? c "target" == some (compactKeyJson stLeanStmt) &&
        jsonBoolField? c "readyToCreate" == some true) &&
      splitCandidates.any (fun c => jsonField? c "target" == some (compactKeyJson stLeanProof) &&
        jsonBoolField? c "readyToCreate" == some false))
  -- 7. Acyclic edge leaving a cyclic node stays `policy-citation-pending`, and off-site citations do not
  --    inject phantom `rendered: false` dependencies into `frontier`.
  let cycA := `edgeFilterA
  let cycB := `edgeFilterB
  let pendD := `edgeFilterD
  let ghostOffsite := `edgeFilterOffsite
  let cycAProse : RealizationKey := ⟨cycA, `P, `verso, `statement⟩
  let cycBProse : RealizationKey := ⟨cycB, `P, `verso, `statement⟩
  let pendDProse : RealizationKey := ⟨pendD, `P, `verso, `statement⟩
  let offsiteCite : UseEdge := {
    source := cycAProse
    authoredSelector := .reachedBase ⟨ghostOffsite, `OtherEdition, `verso⟩ .statement
    selectedTargets := #[]
    edgePurpose := .citation, origin := .manual, intent := .regular, defaultVisible := true
    resolutionOutcome := {} }
  let (filterManifest, filterFrontier) ← buildFixture
    #[(cycA, "Filter A"), (cycB, "Filter B"), (pendD, "Filter D")]
    #[mkCite cycAProse cycB cycBProse .statement,
      mkCite cycBProse cycA cycAProse .statement,
      mkCite cycAProse pendD pendDProse .statement,
      offsiteCite]
  let filterFrontierJson ← IO.ofExcept (executeQuery filterManifest ["frontier", "edgeFilterA"])
  expect "Acyclic citation leaving a cyclic node stays policy-citation-pending while cycle edge is policy-citation-cycle"
    ((jsonArrayField? filterFrontierJson "unresolvedPrerequisites").any fun rows =>
      rows.any (fun r => jsonStringField? r "label" == some "edgeFilterB" &&
        jsonStringField? r "reason" == some "policy-citation-cycle") &&
      rows.any (fun r => jsonStringField? r "label" == some "edgeFilterD" &&
        jsonStringField? r "reason" == some "policy-citation-pending"))
  expect "Off-site unassessed citation does not inject a phantom rendered=false dependency into frontier"
    ((jsonArrayField? filterFrontierJson "dependencies").any fun deps =>
      !deps.any (fun d => jsonStringField? d "label" == some "edgeFilterOffsite"))
  -- 8. An off-site citation without evidence holds the root's target as `policy-citation-unassessed`.
  let unassessedNode := `unassessedCiteNode
  let unassessedProse : RealizationKey := ⟨unassessedNode, `P, `verso, `statement⟩
  let unassessedLean : RealizationKey := ⟨unassessedNode, `P, `lean, `statement⟩
  let unassessedEdge : UseEdge := {
    source := unassessedProse
    authoredSelector := .reachedBase ⟨`missingForeignNode, `OtherEdition, `verso⟩ .statement
    selectedTargets := #[]
    edgePurpose := .citation, origin := .manual, intent := .regular, defaultVisible := true
    resolutionOutcome := {} }
  let (unassessedManifest, _) ← buildFixture #[(unassessedNode, "Unassessed")] #[unassessedEdge]
  let unassessedJson ← IO.ofExcept (executeQuery unassessedManifest ["frontier", "unassessedCiteNode"])
  expect "An off-site citation without evidence holds the root's target as policy-citation-unassessed"
    ((jsonArrayField? unassessedJson "unresolvedPrerequisites").any (fun rows => rows.size == 1 &&
        rows.all fun row => jsonStringField? row "reason" == some "policy-citation-unassessed" &&
          jsonBoolField? row "blocksRoot" == some true) &&
      (jsonArrayField? unassessedJson "nextActions") == some #[] &&
      unassessedLean.node == unassessedNode && filterFrontier.uses.size == 4)

end TypedFrontier

-- Site-wide `vbp query diagnostics` inventory on typed `Frontier.Snapshot` uses and source diagnostics,
-- agreeing with `vbp query stats` counters and `explainedBy` classifications.
#eval show IO Unit from do
  let .ok cleanDiag := executeQuery sampleManifest ["diagnostics"]
    | throw <| IO.userError "Failed to query diagnostics on sampleManifest"
  unless jsonNatField? cleanDiag "failedSelectionCount" == some 0 &&
      jsonNatField? cleanDiag "failedNativeSelectionCount" == some 0 &&
      jsonNatField? cleanDiag "unexplainedFailedSelectionCount" == some 0 &&
      jsonNatField? cleanDiag "sourceDiagnosticCount" == some 0 &&
      (jsonArrayField? cleanDiag "failedSelections").any (·.isEmpty) &&
      (jsonArrayField? cleanDiag "sourceDiagnostics").any (·.isEmpty) do
    throw <| IO.userError s!"Clean manifest diagnostics should be empty: {cleanDiag.compress}"
  let lHeight := label "height_le"
  let lLift := label "one_lift_height"
  let lProse := label "prose_prereq"
  let lLeanUsesProse := label "lean_uses_prose"
  let lLeanUsesStub := label "lean_uses_stub"
  let lOffsiteSrc := label "visible_offsite_src"
  let lHidden := label "bodyless_hidden_docstring_err"
  let lSrcDiag := label "node_with_source_diags"
  let lUncaptured := label "uncaptured_diag_node"
  let completeAssessment : Informal.Validation.NodeAssessment := { statement := some .complete, proof := some .complete }
  let proseAssessment : Informal.Validation.NodeAssessment := {}
  let blockedNativeAssessment : Informal.Validation.NodeAssessment := { statement := some .waiting, proof := some .complete }
  let srcDiagAssessment : Informal.Validation.NodeAssessment := proseAssessment
  let mkBodyless (lbl : Name) (kind : Option Informal.Data.NodeKind := some .theorem)
      (assessment : Option Informal.Validation.NodeAssessment) : Informal.PreviewManifest.NodeRow := {
    label := lbl
    bodyless := some { label := lbl, kind, title := lbl.toString }
    assessment
  }
  let mkFailedEdge (src target : Name) (format : Name) (code : String)
      (defaultVisible ordinaryNative : Bool) : Informal.Frontier.UseEdge := {
    source := ⟨src, `P, format, `statement⟩
    authoredSelector := .bare target
    selectedTargets := #[]
    edgePurpose := if ordinaryNative then .validation else .citation
    resolutionOutcome := { diagnostic := some { code, subject := target.toString, message := s!"{code} for {target}" } }
    origin := .manual, intent := .regular, defaultVisible, ordinaryNative
  }
  let diagManifest : ManifestFile := {
    nodes := #[
      mkBodyless lHeight (some .lemma) (some completeAssessment),
      mkBodyless lLift (some .theorem) (some blockedNativeAssessment),
      mkBodyless lProse (some .lemma) (some proseAssessment),
      mkBodyless lLeanUsesProse (some .theorem) (some blockedNativeAssessment),
      mkBodyless lLeanUsesStub (some .theorem) (some blockedNativeAssessment),
      mkBodyless lOffsiteSrc (some .theorem) (some proseAssessment),
      mkBodyless lHidden (some .lemma) (some proseAssessment),
      mkBodyless lSrcDiag (some .lemma) (some srcDiagAssessment),
      mkBodyless lUncaptured (some .theorem) none
    ]
    frontier := {
      uses := #[
        mkFailedEdge lHidden (label "hidden_missing_offsite") `docstring Informal.Realizations.DiagnosticCode.missingNode false false,
        mkFailedEdge lLift lHeight `lean Informal.Realizations.DiagnosticCode.missingRealization true true,
        mkFailedEdge lLeanUsesProse lProse `lean Informal.Realizations.DiagnosticCode.missingRealization true true,
        mkFailedEdge lLeanUsesStub lProse `lean Informal.Realizations.DiagnosticCode.plannedRealization true true,
        mkFailedEdge lOffsiteSrc (label "missing_offsite_target") `verso Informal.Realizations.DiagnosticCode.missingNode true false
      ]
      sourceDiagnostics := #[
        { node := lSrcDiag, diagnostic := {
            code := "source-association-unavailable", subject := "doc:missing", message := "source document missing" } },
        { node := lSrcDiag, diagnostic := {
            code := "invalid-adoption", subject := "node_with_source_diags", message := "invalid adoption" } },
        { node := .anonymous, diagnostic := {
            code := "policy-quarantine", subject := "policy:example", message := "quarantined policy" } },
        { node := .anonymous,
          document := some { context := Informal.Realizations.Context.forSystem `rocq `PackageA, path := "missing.v" },
          diagnostic := { code := "missing-document", subject := "missing.v", message := "document not found" } },
        { node := .anonymous,
          document := some { context := Informal.Realizations.Context.forSystem `rocq `PackageB, path := "missing.v" },
          diagnostic := { code := "missing-document", subject := "missing.v", message := "document not found" } }
      ]
    }
  }
  let .ok diag := executeQuery diagManifest ["diagnostics"]
    | throw <| IO.userError "Failed to query diagnostics on diagManifest"
  let .ok diagFull := executeQuery diagManifest ["diagnostics", "--full"]
    | throw <| IO.userError "Failed to query diagnostics --full on diagManifest"
  unless (jsonArrayField? diag "failedSelections").any (·.all (fun r => (jsonField? r "selection").isNone)) &&
      (jsonArrayField? diagFull "failedSelections").any (·.all (fun r => (jsonField? r "selection").isSome)) &&
      diag.compress.utf8ByteSize < diagFull.compress.utf8ByteSize do
    throw <| IO.userError "diagnostics default must omit raw selection edge while --full includes it"
  let .ok diagStats := executeQuery diagManifest ["stats"]
    | throw <| IO.userError "Failed to query stats on diagManifest"
  unless jsonNatField? diag "capturedNodeCount" == some 8 &&
      jsonNatField? diag "uncapturedNodeCount" == some 1 &&
      jsonNatField? diag "capturedNodeCount" == jsonNatField? diagStats "capturedNodeCount" &&
      jsonNatField? diag "uncapturedNodeCount" == jsonNatField? diagStats "uncapturedNodeCount" &&
      jsonNatField? diag "failedSelectionCount" == some 5 &&
      jsonNatField? diag "failedNativeSelectionCount" == some 3 &&
      jsonNatField? diag "unexplainedFailedSelectionCount" == some 2 &&
      jsonNatField? diag "failedSelectionCount" == jsonNatField? diagStats "failedSelectionCount" &&
      jsonNatField? diag "failedNativeSelectionCount" == jsonNatField? diagStats "failedNativeSelectionCount" &&
      jsonField? diag "failedSelectionsByCode" == jsonField? diagStats "failedSelectionsByCode" &&
      jsonNatField? diag "sourceDiagnosticCount" == some 5 &&
      jsonNatField? diag "sourceDiagnosticCount" == jsonNatField? diagStats "sourceDiagnosticCount" &&
      (jsonField? diag "sourceDiagnosticsByCode" >>= (jsonNatField? · "source-association-unavailable")) == some 1 &&
      (jsonField? diag "sourceDiagnosticsByCode" >>= (jsonNatField? · "invalid-adoption")) == some 1 &&
      (jsonField? diag "sourceDiagnosticsByCode" >>= (jsonNatField? · "policy-quarantine")) == some 1 &&
      (jsonField? diag "sourceDiagnosticsByCode" >>= (jsonNatField? · "missing-document")) == some 2 do
    throw <| IO.userError s!"Diagnostics summary mismatch: diag={diag.compress}\nstats={diagStats.compress}"
  unless (jsonArrayField? diag "failedSelections").any (fun rows =>
      rows.size == 5 &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "bodyless_hidden_docstring_err" &&
        jsonStringField? r "targetLabel" == some "hidden_missing_offsite" &&
        jsonStringField? r "code" == some "missing-node" &&
        jsonField? r "sourceLocation" == some .null &&
        jsonField? r "explainedBy" == some .null) &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "one_lift_height" &&
        jsonStringField? r "targetLabel" == some "height_le" &&
        jsonStringField? r "targetNativeState" == some "complete" &&
        jsonBoolField? r "selectedByOrdinaryNative" == some true &&
        jsonField? r "explainedBy" == some .null) &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "lean_uses_prose" &&
        jsonStringField? r "targetLabel" == some "prose_prereq" &&
        jsonStringField? r "targetNativeState" == some "prose-only" &&
        jsonStringField? r "code" == some "missing-realization" &&
        jsonStringField? r "explainedBy" == some "prose-only-target") &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "lean_uses_stub" &&
        jsonStringField? r "targetLabel" == some "prose_prereq" &&
        jsonStringField? r "targetNativeState" == some "prose-only" &&
        jsonStringField? r "code" == some "planned-realization" &&
        jsonStringField? r "explainedBy" == some "prose-only-target") &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "visible_offsite_src" &&
        jsonStringField? r "targetLabel" == some "missing_offsite_target" &&
        jsonStringField? r "code" == some "missing-node" &&
        jsonField? r "targetNativeState" == some .null &&
        jsonStringField? r "explainedBy" == some "off-site-missing-target")) do
    throw <| IO.userError s!"Diagnostics failedSelections rows unexpected: {diag.compress}"
  unless (jsonArrayField? diag "sourceDiagnostics").any (fun rows =>
      rows.size == 5 &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "node_with_source_diags" &&
        jsonField? r "document" == some .null &&
        jsonStringField? r "code" == some "source-association-unavailable" &&
        jsonStringField? r "subject" == some "doc:missing" &&
        jsonStringField? r "message" == some "source document missing") &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "node_with_source_diags" &&
        jsonStringField? r "code" == some "invalid-adoption") &&
      rows.any (fun r =>
        jsonField? r "label" == some .null &&
        jsonField? r "sourceNativeState" == some .null &&
        jsonField? r "document" == some .null &&
        jsonStringField? r "code" == some "policy-quarantine" &&
        jsonStringField? r "subject" == some "policy:example") &&
      rows.any (fun r =>
        jsonField? r "label" == some .null &&
        jsonStringField? r "code" == some "missing-document" &&
        (jsonField? r "document" >>= (jsonField? · "context") >>= (jsonStringField? · "project")) == some "PackageA") &&
      rows.any (fun r =>
        jsonField? r "label" == some .null &&
        jsonStringField? r "code" == some "missing-document" &&
        (jsonField? r "document" >>= (jsonField? · "context") >>= (jsonStringField? · "project")) == some "PackageB")) do
    throw <| IO.userError s!"Diagnostics sourceDiagnostics rows unexpected: {diag.compress}"

-- Subcommand help consistency, `vbp serve` option parsing, and filtered `vbp query labels`.
#eval show IO Unit from do
  let mainHelp := VersoBlueprint.Vbp.Main.helpText
  let discoverHelp := VersoBlueprint.Vbp.Main.discoverHelpText
  let serveHelp := VersoBlueprint.Vbp.Main.serveHelpText
  let queryHelp := VersoBlueprint.Vbp.Main.queryHelpText
  let checkHelp := VersoBlueprint.Vbp.Main.checkHelpText
  unless mainHelp.contains "lake exe vbp serve [--site <dir>] [--port <n>]" &&
      mainHelp.contains "labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]" &&
      discoverHelp.contains "lake exe vbp discover" &&
      serveHelp.contains "lake exe vbp serve [--site <dir>] [--port <n>]" &&
      serveHelp.contains "--site <dir>" &&
      serveHelp.contains "--port <n>" &&
      queryHelp.contains "lake exe vbp query [--site <dir>] <selector>" &&
      queryHelp.contains "Query selectors:" &&
      queryHelp.contains "labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]" &&
      checkHelp.contains "lake exe vbp check [--site <dir>]" &&
      checkHelp.contains "--site <dir>" do
    throw <| IO.userError "Subcommand help texts missing expected usage lines"
  for (argv, expected) in [
    (["discover", "--help"], "lake exe vbp discover"),
    (["discover", "-h"], "lake exe vbp discover"),
    (["discover", "help"], "lake exe vbp discover"),
    (["build", "--help"], "lake exe vbp build"),
    (["serve", "--help"], "lake exe vbp serve [--site <dir>] [--port <n>]"),
    (["serve", "-h"], "lake exe vbp serve [--site <dir>] [--port <n>]"),
    (["serve", "help"], "lake exe vbp serve [--site <dir>] [--port <n>]"),
    (["query", "--help"], "Query selectors:"),
    (["query", "-h"], "Query selectors:"),
    (["query", "help"], "Query selectors:"),
    (["check", "--help"], "lake exe vbp check [--site <dir>]"),
    (["check", "-h"], "lake exe vbp check [--site <dir>]"),
    (["check", "help"], "lake exe vbp check [--site <dir>]"),
    (["help", "discover"], "lake exe vbp discover"),
    (["help", "build"], "lake exe vbp build"),
    (["help", "serve"], "lake exe vbp serve [--site <dir>] [--port <n>]"),
    (["help", "query"], "Query selectors:"),
    (["help", "check"], "lake exe vbp check [--site <dir>]")
  ] do
    let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main argv)
    unless code == 0 && out.contains expected do
      throw <| IO.userError s!"Expected exit 0 and '{expected}' for `{argv}`, got code={code}, out={out}"
  let (badHelpOut, badHelpCode) ←
    IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main ["help", "unknown"])
  unless badHelpCode == 2 && badHelpOut.contains "unknown command 'unknown'" do
    throw <| IO.userError s!"Expected exit 2 for `help unknown`, got code={badHelpCode}, out={badHelpOut}"
  let (extraHelpOut, extraHelpCode) ←
    IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main ["help", "query", "extra"])
  unless extraHelpCode == 2 &&
      extraHelpOut.contains "unexpected help argument 'extra'" &&
      !extraHelpOut.contains "unknown command 'query'" do
    throw <| IO.userError
      s!"Expected exit 2 reporting unexpected 'extra' for `help query extra`, got code={extraHelpCode}, out={extraHelpOut}"
  match VersoBlueprint.Vbp.Main.parseServeOptions [] {} with
  | .ok opts =>
      unless opts.site == VersoBlueprint.Vbp.defaultSite && opts.port?.isNone do
        throw <| IO.userError "Unexpected default serve options"
  | .error err => throw <| IO.userError s!"Default serve options failed: {err}"
  match VersoBlueprint.Vbp.Main.parseServeOptions ["--site", "_out/custom", "--port", "8123"] {} with
  | .ok opts =>
      unless opts.site == System.FilePath.mk "_out/custom" && opts.port? == some 8123 do
        throw <| IO.userError "Unexpected custom serve options"
  | .error err => throw <| IO.userError s!"Custom serve options failed: {err}"
  for badServe in [
    ["--site"], ["--site", "--port"], ["--site", "   "],
    ["--port"], ["--port", "abc"], ["--port", "65536"],
    ["--unknown"]
  ] do
    if (VersoBlueprint.Vbp.Main.parseServeOptions badServe {}).isOk then
      throw <| IO.userError s!"Expected parseServeOptions to reject {badServe}"
  let (missingServeOut, missingServeCode) ←
    IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.serveSite ["--site", "_out/does-not-exist-vbp-test"])
  unless missingServeCode == 1 &&
      missingServeOut.contains "missing generated HTML directory" &&
      missingServeOut.contains "lake exe vbp build" do
    throw <| IO.userError
      s!"Expected exit code 1 with build hint for missing serve site, got code={missingServeCode}, out={missingServeOut}"
  let mkRow (name : String) (kind : Option Informal.Data.NodeKind)
      (assessment : Option Informal.Validation.NodeAssessment)
      (owner : Option Name := none) (ownerDisplayName : Option String := none)
      (tags : Array String := #[]) : Informal.PreviewManifest.NodeRow := {
    label := label name
    bodyless := some {
      label := label name, authoredLabel := name, kind, title := name
      owner, ownerDisplayName, tags
    }
    assessment
    completion := assessment.map fun _ =>
      match name with
      | "complete_thm" => ⟨2, 2⟩
      | "prose_lemma" => {}
      | _ => ⟨0, 1⟩
  }
  let filteredLabelsManifest : ManifestFile := {
    nodes := #[
      mkRow "prose_owned" (some .theorem) (some {})
        (owner := some (label "alice")) (ownerDisplayName := some "Alice") (tags := #["nat-add", "compiler"]),
      mkRow "prose_lemma" (some .lemma) (some {}),
      mkRow "complete_thm" (some .theorem) (some { statement := some .complete, proof := some .complete }),
      mkRow "pending_thm" (some .theorem) (some { statement := some .complete }),
      mkRow "lcb_thm" (some .theorem) (some { statement := some .waiting, proof := some .complete }),
      mkRow "actionable_thm" (some .theorem) (some { statement := some .complete, proof := some .unfinished }),
      mkRow "native_blocked_thm" (some .theorem) (some { statement := some .unfinished, proof := some .unfinished }),
      mkRow "uncaptured_node" (some .theorem) none,
      mkRow "bodyless_unknown_kind" none none
    ]
    completion := some { blueprint := ⟨2, 7⟩, nodes := ⟨1, 6⟩, unassessedNodes := 1 }
    frontier := { actions := #[finishNative (label "actionable_thm") `proof] }
  }
  let why ← IO.ofExcept (executeQuery filteredLabelsManifest ["why-not-complete", "prose_owned"])
  let some validation := jsonField? why "validation" | throw <| IO.userError "Missing node progress"
  unless jsonStringField? validation "completionState" == some "incomplete" &&
      jsonStringField? validation "nativeState" == some "prose-only" &&
      (why.getObjValAs? (Array String) "tags").toOption == some #["nat-add", "compiler"] do
    throw <| IO.userError "Explanations must retain the node's requested work, native state and tags"
  let actionableWhy ← IO.ofExcept (executeQuery filteredLabelsManifest ["why-not-complete", "actionable_thm"])
  unless (jsonField? actionableWhy "validation" >>= (jsonStringField? · "actionableStage")) == some "proof" do
    throw <| IO.userError "Explanations must expose the same native stage as the work queue"
  let labelNames (json : Json) : Array String :=
    ((jsonArrayField? json "labels").getD #[]).filterMap (jsonStringField? · "label")
  let queryLabels (args : List String) : IO (Array String) := do
    match executeQuery filteredLabelsManifest ("labels" :: args) with
    | .ok json => pure (labelNames json)
    | .error err => throw <| IO.userError s!"labels {args} failed: {err}"
  unless (← queryLabels []).size == 9 &&
      (← queryLabels ["--native-state", "prose-only"]) == #["prose_owned", "prose_lemma"] &&
      (← queryLabels ["--completion", "complete"]) == #["complete_thm"] &&
      (← queryLabels ["--native-state", "complete"]) == #["complete_thm", "pending_thm"] &&
      (← queryLabels ["--native-state", "complete", "--completion", "incomplete"]) == #["pending_thm"] &&
      (← queryLabels ["--completion", "unassessed"]) == #["prose_lemma"] &&
      (← queryLabels ["--completion", "incomplete", "--native-state", "prose-only"]) == #["prose_owned"] &&
      (← queryLabels ["--native-state", "locally-complete-blocked"]) == #["lcb_thm"] &&
      (← queryLabels ["--native-state", "native-actionable"]) == #["actionable_thm"] &&
      (← queryLabels ["--native-state", "native-blocked"]) == #["native_blocked_thm"] &&
      (← queryLabels ["--completion", "uncaptured"]) == #["uncaptured_node", "bodyless_unknown_kind"] &&
      (← queryLabels ["--owner", "Alice"]) == #["prose_owned"] &&
      (← queryLabels ["--owner", "alice"]) == #["prose_owned"] &&
      (← queryLabels ["--tag", "nat-add", "--tag", "compiler"]) == #["prose_owned"] &&
      (← queryLabels ["--tag", "nat-add", "--tag", "missing-tag"]).isEmpty &&
      (← queryLabels ["--kind", "Lemma"]) == #["prose_lemma"] &&
      (← queryLabels ["--kind", "unknown"]) == #["bodyless_unknown_kind"] &&
      (← queryLabels ["--native-state", "prose-only", "--owner", "Alice", "--tag", "compiler", "--kind", "theorem"]) == #["prose_owned"] do
    throw <| IO.userError "Filtered labels query mismatch"
  let .error migration := VersoBlueprint.Vbp.parseQueryPlan ["labels", "--state", "complete"]
    | throw <| IO.userError "The old state selector changed meaning silently"
  unless migration.contains "--completion" && migration.contains "--native-state" do
    throw <| IO.userError "Missing labels migration guidance"
  for args in [["--offset"], ["--limit", "0"], ["--offset", "-1"], ["--limit", "bad"],
      ["--limit", "1", "--limit", "2"], ["--offset", "0", "--offset", "2"], ["extra"]] do
    if (VersoBlueprint.Vbp.parseQueryPlan ("outstanding" :: args)).isOk then
      throw <| IO.userError s!"Accepted invalid outstanding arguments {args}"
  for badLabels in [
    ["labels", "--completion"],
    ["labels", "--completion", "bogus"],
    ["labels", "--completion", "prose-only"],
    ["labels", "--native-state", "incomplete"],
    ["labels", "--native-state", "complete", "--native-state", "complete"],
    ["labels", "--completion", "complete", "--completion", "prose-only"],
    ["labels", "--owner"],
    ["labels", "--owner", "--tag"],
    ["labels", "--owner", "Alice", "--owner", "Bob"],
    ["labels", "--tag"],
    ["labels", "--tag", "   "],
    ["labels", "--kind"],
    ["labels", "--kind", "bogus"],
    ["labels", "--kind", "lemma", "--kind", "theorem"],
    ["labels", "--unknown", "x"],
    ["labels", "extra"]
  ] do
    if (VersoBlueprint.Vbp.parseQueryPlan badLabels).isOk then
      throw <| IO.userError s!"Expected parseQueryPlan to reject {badLabels}"
  for validSitePlacement in [
    ["--site", "_out/custom", "labels", "--kind", "lemma"],
    ["labels", "--site", "_out/custom", "--kind", "lemma"],
    ["labels", "--kind", "lemma", "--site", "_out/custom"]
  ] do
    match VersoBlueprint.Vbp.Main.parseQuerySiteOptions validSitePlacement {} with
    | .ok opts =>
        unless opts.site.toString == "_out/custom" && opts.rest == ["labels", "--kind", "lemma"] do
          throw <| IO.userError s!"Unexpected parseQuerySiteOptions for {validSitePlacement}"
    | .error err =>
        throw <| IO.userError s!"parseQuerySiteOptions failed for {validSitePlacement}: {err}"
  for malformedQueryWithSite in [
    ["query", "labels", "--kind", "--site", "_out/does-not-exist-vbp-test", "lemma"],
    ["query", "labels", "--completion", "--site", "_out/does-not-exist-vbp-test", "complete"],
    ["query", "labels", "--native-state", "--site", "_out/does-not-exist-vbp-test", "complete"],
    ["query", "labels", "--owner", "--site", "_out/does-not-exist-vbp-test", "Alice"],
    ["query", "labels", "--tag", "--site", "_out/does-not-exist-vbp-test", "nat-add"]
  ] do
    let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main malformedQueryWithSite)
    unless code == 2 && out.contains "got option '--site'" do
      throw <| IO.userError
        s!"Expected exit 2 rejecting --site as filter value for {malformedQueryWithSite}, got code={code}, out={out}"
  for sel in ["stats", "diagnostics", "prose-backlog", "selectors"] do
    let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main [sel])
    let hint := s!"did you mean 'lake exe vbp query {sel}'?"
    unless code == 2 && out.contains hint do
      throw <| IO.userError s!"Expected exit 2 with '{hint}' for `{sel}`, got code={code}, out={out}"
  let (bogusOut, bogusCode) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main ["bogus-cmd"])
  unless bogusCode == 2 && bogusOut.contains "unknown command 'bogus-cmd'" && !bogusOut.contains "did you mean" do
    throw <| IO.userError s!"Unexpected output for bogus-cmd: code={bogusCode}, out={bogusOut}"
  for badBacklog in [
    ["prose-backlog", "--ready-only", "--ready-only"],
    ["prose-backlog", "--unknown"],
    ["prose-backlog", "extra"]
  ] do
    if (VersoBlueprint.Vbp.parseQueryPlan badBacklog).isOk then
      throw <| IO.userError s!"Expected parseQueryPlan to reject {badBacklog}"
  for validBacklogSite in [
    ["--site", "_out/custom", "prose-backlog", "--ready-only"],
    ["prose-backlog", "--site", "_out/custom", "--ready-only"],
    ["prose-backlog", "--ready-only", "--site", "_out/custom"]
  ] do
    match VersoBlueprint.Vbp.Main.parseQuerySiteOptions validBacklogSite {} with
    | .ok opts =>
        unless opts.site.toString == "_out/custom" && opts.rest == ["prose-backlog", "--ready-only"] do
          throw <| IO.userError s!"Unexpected parseQuerySiteOptions for {validBacklogSite}"
    | .error err =>
        throw <| IO.userError s!"parseQuerySiteOptions failed for {validBacklogSite}: {err}"
  unless VersoBlueprint.Vbp.querySelectorValueOptions "labels" == ["--completion", "--native-state", "--owner", "--tag", "--kind"] &&
      (VersoBlueprint.Vbp.querySelectorValueOptions "prose-backlog").isEmpty &&
      (VersoBlueprint.Vbp.querySelectorValueOptions "stats").isEmpty do
    throw <| IO.userError "Unexpected querySelectorValueOptions metadata"
  -- `vbp discover` top-level module guess must handle bare `import Blueprint`,
  -- qualified `import Pkg.Blueprint`, and `%doc ...` (with `%doc` taking precedence).
  unless VersoBlueprint.Vbp.Main.topLevelBlueprintModuleFromSource?
        "import VersoBlueprint\nimport Blueprint\ndef main := blueprintMain\n" == some "Blueprint" &&
      VersoBlueprint.Vbp.Main.topLevelBlueprintModuleFromSource?
        "import Foo.Blueprint\ndef main := blueprintMain\n" == some "Foo.Blueprint" &&
      VersoBlueprint.Vbp.Main.topLevelBlueprintModuleFromSource?
        "import Blueprint\ndef main := blueprintMain (%doc Custom.Manual)\n" == some "Custom.Manual" &&
      VersoBlueprint.Vbp.Main.topLevelBlueprintModuleFromSource?
        "import VersoBlueprint\ndef main := pure 0\n" == none do
    throw <| IO.userError "Unexpected topLevelBlueprintModuleFromSource? results"
  -- Missing `--site` diagnostics must not double `html-multi/html-multi` and must include
  -- the resolved absolute path for relative `--site` arguments, while a valid nested
  -- `html-multi/html-multi` output root (from `vbp build --output html-multi`) still resolves.
  let missingRelSite := System.FilePath.mk "_out" / "missing-vbp-site" / "html-multi"
  let missingRelSiteSlash := System.FilePath.mk s!"{missingRelSite}/"
  let htmlMultiNoDouble ← VersoBlueprint.Vbp.htmlDirForSite missingRelSite
  let htmlMultiSlash ← VersoBlueprint.Vbp.htmlDirForSite missingRelSiteSlash
  unless htmlMultiNoDouble == missingRelSite && htmlMultiSlash == missingRelSiteSlash do
    throw <| IO.userError s!"htmlDirForSite unexpectedly doubled html-multi: {htmlMultiNoDouble}, {htmlMultiSlash}"
  let expectedRelManifest := missingRelSite / "-verso-data" / Informal.PreviewManifest.manifestFilename
  let doubledHtmlMulti := (System.FilePath.mk "html-multi" / "html-multi").toString
  let (missingCheckOut, missingCheckCode) ← IO.FS.withIsolatedStreams
    (VersoBlueprint.Vbp.Main.main ["check", "--site", missingRelSite.toString])
  unless missingCheckCode == 1 &&
      missingCheckOut.contains s!"missing Blueprint manifest at {expectedRelManifest}" &&
      !missingCheckOut.contains doubledHtmlMulti &&
      missingCheckOut.contains "(resolved: " do
    throw <| IO.userError s!"Unexpected missing manifest error for html-multi site: code={missingCheckCode}, out={missingCheckOut}"
  IO.FS.withTempDir fun tmpDir => do
    let absMissingSite := tmpDir / "does-not-exist-vbp-abs-site"
    let expectedAbsManifest := absMissingSite / "html-multi" / "-verso-data" / Informal.PreviewManifest.manifestFilename
    let (absMissingOut, absMissingCode) ← IO.FS.withIsolatedStreams
      (VersoBlueprint.Vbp.Main.main ["check", "--site", absMissingSite.toString])
    unless absMissingCode == 1 &&
        absMissingOut.contains s!"missing Blueprint manifest at {expectedAbsManifest};" &&
        !absMissingOut.contains "(resolved: " do
      throw <| IO.userError s!"Unexpected missing manifest error for absolute site: code={absMissingCode}, out={absMissingOut}"
    -- A valid output root named `html-multi` containing a nested `html-multi/-verso-data/blueprint-manifest.json`
    -- (from `vbp build --output html-multi`) must still resolve to its nested `html-multi` directory.
    let nestedRoot := tmpDir / "html-multi"
    let nestedHtmlDir := nestedRoot / "html-multi"
    let nestedDataDir := nestedHtmlDir / "-verso-data"
    IO.FS.createDirAll nestedDataDir
    IO.FS.writeFile (nestedDataDir / Informal.PreviewManifest.manifestFilename) "{}"
    let resolvedNested ← VersoBlueprint.Vbp.htmlDirForSite nestedRoot
    unless resolvedNested == nestedHtmlDir do
      throw <| IO.userError s!"htmlDirForSite hid valid nested html-multi site: expected {nestedHtmlDir}, got {resolvedNested}"
  -- `--full` flag validation on `frontier`, `prose-backlog`, and `diagnostics`,
  -- including single-dash labels (`-draft`) and `--`-escaped option-like labels (`--full`).
  for validFull in [
    ["frontier", "addition_assoc"],
    ["frontier", "addition_assoc", "--full"],
    ["frontier", "--full", "addition_assoc"],
    ["frontier", "-draft"],
    ["frontier", "-draft", "--full"],
    ["frontier", "--full", "-draft"],
    ["frontier", "--", "--full"],
    ["frontier", "--full", "--", "--full"],
    ["frontier", "--", "--full", "--full"],
    ["frontier", "--", "-draft"],
    ["prose-backlog"],
    ["prose-backlog", "--full"],
    ["prose-backlog", "--ready-only"],
    ["prose-backlog", "--ready-only", "--full"],
    ["prose-backlog", "--full", "--ready-only"],
    ["diagnostics"],
    ["diagnostics", "--full"]
  ] do
    unless (VersoBlueprint.Vbp.parseQueryPlan validFull).isOk do
      throw <| IO.userError s!"Expected parseQueryPlan to accept {validFull}"
  for badFull in [
    ["frontier"],
    ["frontier", "--full"],
    ["frontier", "--"],
    ["frontier", "--bogus"],
    ["frontier", "addition_assoc", "--bogus"],
    ["frontier", "addition_assoc", "--full", "--full"],
    ["frontier", "--full", "--full"],
    ["prose-backlog", "--bogus"],
    ["prose-backlog", "--full", "--full"],
    ["prose-backlog", "--ready-only", "--full", "--ready-only"],
    ["prose-backlog", "--full", "--ready-only", "--full"],
    ["diagnostics", "--bogus"],
    ["diagnostics", "--full", "--full"]
  ] do
    if (VersoBlueprint.Vbp.parseQueryPlan badFull).isOk then
      throw <| IO.userError s!"Expected parseQueryPlan to reject {badFull}"
  -- Resolve dash-prefixed labels (`-draft`, `--full`, `--site`) in compact and `--full` modes,
  -- including end-to-end through the CLI entry point so `--` protects `--site` labels.
  let dashManifest : ManifestFile := {
    nodes := #[
      mkRow "-draft" (some .theorem) none,
      mkRow "--full" (some .theorem) none,
      mkRow "--site" (some .theorem) none,
      mkRow "--" (some .theorem) none
    ]
  }
  for (argv, expectedLabel) in [
    (["frontier", "-draft"], "-draft"),
    (["frontier", "-draft", "--full"], "-draft"),
    (["frontier", "--full", "-draft"], "-draft"),
    (["frontier", "--", "--full"], "--full"),
    (["frontier", "--full", "--", "--full"], "--full"),
    (["frontier", "--", "--full", "--full"], "--full"),
    (["frontier", "--", "--site"], "--site"),
    (["frontier", "--full", "--", "--site"], "--site"),
    (["frontier", "--", "--site", "--full"], "--site")
  ] do
    match executeQuery dashManifest argv with
    | .ok res =>
        unless jsonStringField? res "label" == some expectedLabel &&
            (jsonField? res "error").isNone &&
            (jsonField? res "target").isSome do
          throw <| IO.userError s!"Expected resolved target for '{expectedLabel}' in {argv}, got {res.compress}"
    | .error err =>
        throw <| IO.userError s!"Expected {argv} to resolve dash-prefixed label: {err}"
  IO.FS.withTempDir fun tmpDir => do
    let siteDir := tmpDir / "dash-site"
    let dataDir := siteDir / "html-multi" / "-verso-data"
    IO.FS.createDirAll dataDir
    IO.FS.writeFile (dataDir / Informal.PreviewManifest.manifestFilename) (toJson dashManifest).compress
    for cliArgs in [
      ["query", "--site", siteDir.toString, "frontier", "--", "--site"],
      ["query", "--site", siteDir.toString, "frontier", "--full", "--", "--site"],
      ["query", "frontier", "--", "--site", "--site", siteDir.toString],
      ["query", "frontier", "--full", "--", "--site", "--site", siteDir.toString],
      ["query", "--site", siteDir.toString, "frontier", "-draft"],
      ["query", "--site", siteDir.toString, "frontier", "-draft", "--full"]
    ] do
      let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main cliArgs)
      let parsed := Json.parse out
      unless code == 0 &&
          parsed.toOption.any (fun j => (jsonField? j "error").isNone && (jsonField? j "target").isSome) do
        throw <| IO.userError s!"CLI frontier failed for {cliArgs}: code={code}, out={out}"
    -- Ensure `--` escape stays scoped to `frontier` and does not break `node -- --site <dir>`.
    for nodeArgs in [
      ["query", "--site", siteDir.toString, "node", "--"],
      ["query", "node", "--", "--site", siteDir.toString]
    ] do
      let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main nodeArgs)
      let parsed := Json.parse out
      unless code == 0 &&
          parsed.toOption.any (fun j => (jsonField? j "error").isNone && jsonStringField? j "label" == some "--") do
        throw <| IO.userError s!"CLI node '--' failed for {nodeArgs}: code={code}, out={out}"
  -- Compact references must distinguish dot-colliding format/role pairs and distinct ObjectKey contexts.
  let rootKey : Informal.Realizations.RealizationKey := ⟨label "injective_root", `P, `verso, `statement⟩
  let ambigA : Informal.Realizations.RealizationKey := ⟨label "injective_dep", `P, `custom.lang, `proof⟩
  let ambigB : Informal.Realizations.RealizationKey := ⟨label "injective_dep", `P, `custom, `lang.proof⟩
  let objA : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `PkgA, "Shared.decl"⟩
  let objB : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `PkgB, "Shared.decl"⟩
  let reqA : Informal.Realizations.RequirementKey := ⟨.declaration ambigA objA, `proof⟩
  let reqB : Informal.Realizations.RequirementKey := ⟨.declaration ambigA objB, `proof⟩
  let injManifest : ManifestFile := {
    nodes := #[
      mkRow "injective_root" (some .theorem) none,
      mkRow "injective_dep" (some .theorem) none
    ]
    frontier := {
      uses := #[
        { source := rootKey, authoredSelector := .exact ambigA, selectedTargets := #[ambigA],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular,
          defaultVisible := true },
        { source := rootKey, authoredSelector := .exact ambigB, selectedTargets := #[ambigB],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular,
          defaultVisible := true }
      ]
      requirements := #[
        { key := reqA, prerequisites := #[], status := .pending, ordinaryNative := true },
        { key := reqB, prerequisites := #[], status := .pending, ordinaryNative := true }
      ]
      actions := #[
        { action := .finishNative reqA, anchors := #[ambigA] },
        { action := .finishNative reqB, anchors := #[ambigA] }
      ]
    }
  }
  let .ok injRes := executeQuery injManifest ["frontier", "injective_root"]
    | throw <| IO.userError "Failed to query compact frontier for injectivity check"
  let depRefs := ((jsonArrayField? injRes "dependencies").getD #[]).filterMap (jsonField? · "realization")
  let actionTos := ((jsonArrayField? injRes "nextActions").getD #[]).filterMap fun row =>
    (jsonArrayField? row "path").bind (fun steps => steps[1]?.bind (jsonField? · "to"))
  unless depRefs.size == 2 && depRefs[0]? != depRefs[1]? do
    throw <| IO.userError s!"Compact dependency realizations collided for dot-ambiguous format/role: {injRes.compress}"
  unless actionTos.size == 2 && actionTos[0]? != actionTos[1]? do
    throw <| IO.userError s!"Compact requirement refs collided for distinct ObjectKey contexts: {injRes.compress}"
  -- Open-frontier pruning: default `frontier` omits settled/completed ancestors and completed
  -- relations (counting them in `counts.omittedCompletedAncestors` / `omittedCompletedRelations`)
  -- while retaining open/pending ancestors, non-complete relations, and actions; `--full` returns all.
  let openRootKey : Informal.Realizations.RealizationKey := ⟨label "open_root", `P, `verso, `statement⟩
  let doneProse : Informal.Realizations.RealizationKey := ⟨label "done_anc", `P, `verso, `statement⟩
  let doneLean : Informal.Realizations.RealizationKey := ⟨label "done_anc", `P, `lean, `proof⟩
  let openLean : Informal.Realizations.RealizationKey := ⟨label "open_anc", `P, `lean, `proof⟩
  let openObj : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `P, "Open.thm"⟩
  let openReq : Informal.Realizations.RequirementKey := ⟨.declaration openLean openObj, `proof⟩
  let doneLinkKey : Informal.Realizations.TranslationKey := ⟨`P, `done_formal⟩
  let openLinkKey : Informal.Realizations.TranslationKey := ⟨`P, `open_review⟩
  let mkAddr (k : Informal.Realizations.RealizationKey) : Informal.RealizationDisplay.Address :=
    { key := k, node := Informal.PreviewManifest.labelString k.node, slug := k.role.toString }
  let doneLink : Informal.RealizationDisplay.Link := {
    key := doneLinkKey, name := "formalization", kind := "formalization",
    source := #[mkAddr doneProse], target := #[mkAddr doneLean],
    standing := .complete, coverageResult := some .complete
  }
  let openLink : Informal.RealizationDisplay.Link := {
    key := openLinkKey, name := "correspondence", kind := "correspondence",
    source := #[mkAddr openRootKey], target := #[mkAddr openLean],
    standing := .awaitingReview, hasCorrespondenceContract := true, correspondenceResult := some .pending
  }
  let pruneManifest : ManifestFile := {
    nodes := #[
      { mkRow "open_root" (some .theorem) none with
        realizations := {
          realizations := #[{ key := openRootKey, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed }]
          links := #[openLink]
        } },
      { mkRow "done_anc" (some .theorem) (some { statement := some .complete, proof := some .complete }) with
        realizations := {
          realizations := #[
            { key := doneProse, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed },
            { key := doneLean, slug := "lean", project := "P", language := "lean", system := some `lean, role := "proof", standing := .complete }
          ]
          links := #[doneLink]
        } },
      { mkRow "open_anc" (some .theorem) (some { statement := some .complete, proof := some .unfinished }) with
        realizations := {
          realizations := #[
            { key := openLean, slug := "lean", project := "P", language := "lean", system := some `lean, role := "proof", standing := .unfinished }
          ]
        } }
    ]
    frontier := {
      uses := #[
        { source := openRootKey, authoredSelector := .exact doneProse, selectedTargets := #[doneProse],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true },
        { source := doneLean, authoredSelector := .exact openLean, selectedTargets := #[openLean],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      relations := #[
        { key := doneLinkKey, kind := .formalization, source := #[doneProse], target := #[doneLean] },
        { key := openLinkKey, kind := .correspondence, source := #[openRootKey], target := #[openLean] }
      ]
      requirements := #[
        { key := openReq, prerequisites := #[], status := .pending, ordinaryNative := true }
      ]
      actions := #[
        { action := .finishNative openReq, anchors := #[openLean] }
      ]
    }
  }
  let .ok pruned := executeQuery pruneManifest ["frontier", "open_root"]
    | throw <| IO.userError "Failed to query open frontier for pruning test"
  let .ok prunedFull := executeQuery pruneManifest ["frontier", "open_root", "--full"]
    | throw <| IO.userError "Failed to query full frontier for pruning test"
  unless (jsonArrayField? pruned "dependencies").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "label")) == some "open_anc") &&
      (jsonArrayField? pruned "relations").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "name")) == some "correspondence") &&
      (jsonArrayField? pruned "nextActions").any (·.size == 1) &&
      (jsonField? pruned "counts" >>= (jsonNatField? · "ancestors")) == some 1 &&
      (jsonField? pruned "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 2 &&
      (jsonField? pruned "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 1 &&
      (jsonArrayField? prunedFull "dependencies").any (·.size == 3) &&
      (jsonArrayField? prunedFull "relations").any (·.size == 2) &&
      (jsonField? prunedFull "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 &&
      (jsonField? prunedFull "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 0 &&
      pruned.compress.utf8ByteSize < prunedFull.compress.utf8ByteSize do
    throw <| IO.userError s!"Open-frontier pruning mismatch: compact={pruned.compress}\nfull={prunedFull.compress}"
  -- Regression 1: a completed native assessment must NOT hide an unfinished prose requirement or diagnostic.
  let proseReqRoot : Informal.Realizations.RealizationKey := ⟨label "prose_req_root", `P, `verso, `statement⟩
  let proseReqAnc : Informal.Realizations.RealizationKey := ⟨label "prose_req_anc", `P, `verso, `statement⟩
  let proseReviewReq : Informal.Realizations.RequirementKey := ⟨.realization proseReqAnc, `proseReview⟩
  let proseReqManifest : ManifestFile := {
    nodes := #[
      { mkRow "prose_req_root" (some .theorem) none with
        realizations := { realizations := #[{ key := proseReqRoot, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed }] } },
      { mkRow "prose_req_anc" (some .theorem) (some { statement := some .complete, proof := some .complete }) with
        realizations := { realizations := #[{ key := proseReqAnc, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed }] } }
    ]
    frontier := {
      uses := #[
        { source := proseReqRoot, authoredSelector := .exact proseReqAnc, selectedTargets := #[proseReqAnc],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      requirements := #[
        { key := proseReviewReq, prerequisites := #[], status := .unassessed, ordinaryNative := false }
      ]
    }
  }
  let .ok proseReqRes := executeQuery proseReqManifest ["frontier", "prose_req_root"]
    | throw <| IO.userError "Failed to query frontier for unfinished prose requirement test"
  unless (jsonArrayField? proseReqRes "dependencies").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "label")) == some "prose_req_anc") &&
      (jsonField? proseReqRes "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 do
    throw <| IO.userError s!"Unfinished prose requirement was wrongly pruned: {proseReqRes.compress}"
  -- Regression 1b: a realization-level reason (e.g. `content-unavailable`) must NOT be pruned even with `requiredComplete == true`.
  let proseReasonManifest : ManifestFile := {
    nodes := #[
      { mkRow "prose_req_root" (some .theorem) none with
        realizations := { realizations := #[{ key := proseReqRoot, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed }] } },
      { mkRow "prose_req_anc" (some .theorem) (some { statement := some .complete, proof := some .complete }) with
        realizations := { realizations := #[{
          key := proseReqAnc, slug := "verso", project := "P", language := "verso", role := "statement",
          standing := .unassessed,
          reasons := #[{ code := "content-unavailable", message := "Selected canonical source is empty." }]
        }] } }
    ]
    frontier := {
      uses := #[
        { source := proseReqRoot, authoredSelector := .exact proseReqAnc, selectedTargets := #[proseReqAnc],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
    }
  }
  let .ok proseReasonRes := executeQuery proseReasonManifest ["frontier", "prose_req_root"]
    | throw <| IO.userError "Failed to query frontier for prose reason test"
  unless (jsonArrayField? proseReasonRes "dependencies").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "label")) == some "prose_req_anc") &&
      (jsonField? proseReasonRes "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 do
    throw <| IO.userError s!"Prose realization with content-unavailable reason was wrongly pruned: {proseReasonRes.compress}"
  -- Regression 2: deduplicating a review action must keep ALL reachable off-site anchors open,
  -- and an off-site relation with a pending check (no display row and no review action) must keep both endpoints open.
  let revRoot : Informal.Realizations.RealizationKey := ⟨label "multi_anchor_root", `P, `verso, `statement⟩
  let offA : Informal.Realizations.RealizationKey := ⟨label "offsite_anchor_a", `P, `lean, `statement⟩
  let offB : Informal.Realizations.RealizationKey := ⟨label "offsite_anchor_b", `P, `lean, `statement⟩
  let offReqA : Informal.Realizations.RequirementKey := ⟨.realization offA, `checked⟩
  let offReqB : Informal.Realizations.RequirementKey := ⟨.realization offB, `checked⟩
  let offLink : Informal.Realizations.TranslationKey := ⟨`P, `offsite_corr⟩
  let offLinkReq : Informal.Realizations.RequirementKey := ⟨.translation offLink, `review⟩
  let multiAnchorManifest : ManifestFile := {
    nodes := #[
      { mkRow "multi_anchor_root" (some .theorem) none with
        realizations := { realizations := #[{ key := revRoot, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed }] } }
    ]
    frontier := {
      uses := #[
        { source := revRoot, authoredSelector := .exact offA, selectedTargets := #[offA],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true },
        { source := revRoot, authoredSelector := .exact offB, selectedTargets := #[offB],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      relations := #[
        { key := offLink, kind := .correspondence, source := #[offA], target := #[offB] }
      ]
      requirements := #[
        { key := offReqA, prerequisites := #[], status := .complete, ordinaryNative := false },
        { key := offReqB, prerequisites := #[], status := .complete, ordinaryNative := false },
        { key := offLinkReq, prerequisites := #[], status := .pending, ordinaryNative := false }
      ]
      actions := #[
        { action := .reviewCorrespondence offLink offLinkReq, anchors := #[offA, offB] }
      ]
    }
  }
  -- Two roles of one node reach the same review. Filtering a single node-wide
  -- witness by its first step would lose one role. Only the proof cites ambigA.
  let proofRoot := { revRoot with role := `proof }
  let cite (source target : Informal.Realizations.RealizationKey) : Informal.Frontier.UseEdge :=
    { source, authoredSelector := .exact target, selectedTargets := #[target],
      edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular,
      defaultVisible := true }
  let splitGoals : ManifestFile := { multiAnchorManifest with
    frontier := { multiAnchorManifest.frontier with
      uses := #[cite revRoot offA, cite proofRoot offB, cite proofRoot ambigA]
      requirements := multiAnchorManifest.frontier.requirements.push
        { key := reqA, prerequisites := #[], status := .pending, ordinaryNative := true }
      actions := multiAnchorManifest.frontier.actions.push
        { action := .finishNative reqA, anchors := #[ambigA] } } }
  let queryGoals := VersoBlueprint.Vbp.Navigation.prepare splitGoals
  let unknown := { revRoot with role := `unknown }
  unless (queryGoals.directUses? revRoot).any (fun uses => uses.flatMap (·.selectedTargets) == #[offA]) &&
      (queryGoals.directUses? proofRoot).any (fun uses => uses.flatMap (·.selectedTargets) == #[offB, ambigA]) &&
      (queryGoals.directUses? offA).any Array.isEmpty && (queryGoals.directUses? unknown).isNone &&
      (queryGoals.reachableActions? unknown).isNone do
    throw <| IO.userError "Direct uses must respect the exact root, including its role"
  let review := Informal.Frontier.Action.reviewCorrespondence offLink offLinkReq
  for (root, endpoint) in #[(revRoot, offA), (proofRoot, offB)] do
    let some routes := queryGoals.reachableActions? root | throw <| IO.userError "Missing root"
    let #[route] := routes.filter (·.action == review) | throw <| IO.userError "Expected one shared review"
    unless route.reviewAnchor? == some endpoint &&
        route.path.map (·.source) == #[.realization root, .realization endpoint] &&
        route.path.map (·.edgePurpose) == #[.citation, .relation] &&
        route.path.back?.any (·.target == .requirement offLinkReq) &&
        routes.any (·.action == .finishNative reqA) == (root == proofRoot) do
      throw <| IO.userError "A shared review must retain each route and exclude sibling-only work"
  let combined ← IO.ofExcept (executeQuery splitGoals ["frontier", "multi_anchor_root"])
  let union ← typedActions combined
  unless union.size == 2 && union.contains review && union.contains (.finishNative reqA) do
    throw <| IO.userError "Node navigation must emit each shared action once"
  let endpointResult ← IO.ofExcept (executeQuery
    { multiAnchorManifest with nodes := #[mkRow "offsite_anchor_b" (some .theorem) none] }
    ["frontier", "offsite_anchor_b", "--full"])
  let some #[endpointReview] := jsonArrayField? endpointResult "nextActions"
    | throw <| IO.userError "Expected one endpoint review"
  unless jsonStringField? endpointReview "label" == some "offsite_anchor_b" &&
      (jsonArrayField? endpointReview "path").any (fun steps => steps.size == 1 &&
        (steps[0]?.bind (jsonStringField? · "edgePurpose")) == some "relation") do
    throw <| IO.userError "Endpoint navigation must explain why a review is reachable"
  let .ok multiRes := executeQuery multiAnchorManifest ["frontier", "multi_anchor_root"]
    | throw <| IO.userError "Failed to query frontier for multi-anchor review test"
  unless (jsonArrayField? multiRes "nextActions").any (·.size == 1) &&
      (jsonArrayField? multiRes "dependencies").any (fun rows =>
        rows.size == 2 &&
        rows.any (jsonStringField? · "label" == some "offsite_anchor_a") &&
        rows.any (jsonStringField? · "label" == some "offsite_anchor_b")) &&
      (jsonField? multiRes "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 do
    throw <| IO.userError s!"Deduplicated review action dropped an off-site anchor: {multiRes.compress}"
  let offCheckManifest : ManifestFile := {
    multiAnchorManifest with
    frontier := { multiAnchorManifest.frontier with actions := #[] }
  }
  let some #[] := (VersoBlueprint.Vbp.Navigation.prepare offCheckManifest).reachableActions? revRoot
    | throw <| IO.userError "A known root with pending checks but no action must yield an empty result"
  let .ok offCheckRes := executeQuery offCheckManifest ["frontier", "multi_anchor_root"]
    | throw <| IO.userError "Failed to query frontier for off-site pending relation check test"
  unless (jsonArrayField? offCheckRes "dependencies").any (fun rows =>
        rows.size == 2 &&
        rows.any (jsonStringField? · "label" == some "offsite_anchor_a") &&
        rows.any (jsonStringField? · "label" == some "offsite_anchor_b")) &&
      (jsonField? offCheckRes "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 do
    throw <| IO.userError s!"Off-site relation with pending check dropped endpoints: {offCheckRes.compress}"
  -- Regression 2b: an unassessed off-site correspondence (no requirements) keeps both completed endpoints open
  -- identically whether both endpoints are off-site or one is rendered on-site.
  let unassessedCorrOffsite : ManifestFile := {
    nodes := #[
      { mkRow "multi_anchor_root" (some .theorem) none with
        realizations := { realizations := #[{ key := revRoot, slug := "verso", project := "P", language := "verso", role := "statement", standing := .unassessed }] } }
    ]
    frontier := {
      uses := #[
        { source := revRoot, authoredSelector := .exact offA, selectedTargets := #[offA],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true },
        { source := revRoot, authoredSelector := .exact offB, selectedTargets := #[offB],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      relations := #[
        { key := offLink, kind := .correspondence, source := #[offA], target := #[offB], standing := .unassessed }
      ]
      requirements := #[
        { key := offReqA, prerequisites := #[], status := .complete, ordinaryNative := false },
        { key := offReqB, prerequisites := #[], status := .complete, ordinaryNative := false }
      ]
    }
  }
  let unassessedCorrLink : Informal.RealizationDisplay.Link := {
    key := offLink, name := "offsite_corr", kind := "correspondence",
    source := #[mkAddr offA], target := #[mkAddr offB], standing := .unassessed
  }
  let unassessedCorrPartial : ManifestFile := {
    unassessedCorrOffsite with
    nodes := unassessedCorrOffsite.nodes.push {
      mkRow "offsite_anchor_a" (some .theorem) none with
      realizations := {
        realizations := #[{ key := offA, slug := "lean", project := "P", language := "lean", system := some `lean, role := "statement", standing := .complete }]
        links := #[unassessedCorrLink]
      }
    }
  }
  for (layoutName, m) in [("both-offsite", unassessedCorrOffsite), ("one-rendered", unassessedCorrPartial)] do
    let .ok res := executeQuery m ["frontier", "multi_anchor_root"]
      | throw <| IO.userError s!"Failed to query frontier for unassessed correspondence ({layoutName})"
    let .ok resFull := executeQuery m ["frontier", "multi_anchor_root", "--full"]
      | throw <| IO.userError s!"Failed to query full frontier for unassessed correspondence ({layoutName})"
    unless (jsonArrayField? res "dependencies").any (fun rows =>
          rows.size == 2 &&
          rows.any (jsonStringField? · "label" == some "offsite_anchor_a") &&
          rows.any (jsonStringField? · "label" == some "offsite_anchor_b")) &&
        (jsonArrayField? res "relations").any (fun rows =>
          rows.size == 1 && (rows[0]?.bind (jsonStringField? · "name")) == some "offsite_corr") &&
        (jsonArrayField? resFull "relations").any (fun rows =>
          rows.size == 1 && (rows[0]?.bind (jsonField? · "key") >>= (jsonStringField? · "name")) == some "offsite_corr") &&
        (jsonField? res "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 &&
        (jsonField? res "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 0 do
      throw <| IO.userError s!"Unassessed correspondence ({layoutName}) lost endpoints or relation: compact={res.compress}\nfull={resFull.compress}"
  -- Completed off-site correspondence: omitted in compact mode (`omittedCompletedRelations == 1`),
  -- emitted with its captured key and standing under `--full`.
  let completeCorrOffsite : ManifestFile := {
    unassessedCorrOffsite with
    frontier := {
      unassessedCorrOffsite.frontier with
      relations := #[
        { key := offLink, kind := .correspondence, source := #[offA], target := #[offB], standing := .complete }
      ]
    }
  }
  let .ok completeOffCompact := executeQuery completeCorrOffsite ["frontier", "multi_anchor_root"]
    | throw <| IO.userError "Failed to query compact frontier for complete off-site correspondence"
  let .ok completeOffFull := executeQuery completeCorrOffsite ["frontier", "multi_anchor_root", "--full"]
    | throw <| IO.userError "Failed to query full frontier for complete off-site correspondence"
  unless (jsonArrayField? completeOffCompact "dependencies").any Array.isEmpty &&
      (jsonArrayField? completeOffCompact "relations").any Array.isEmpty &&
      (jsonField? completeOffCompact "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 2 &&
      (jsonField? completeOffCompact "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 1 &&
      (jsonArrayField? completeOffFull "relations").any (fun rows =>
        rows.size == 1 &&
        (rows[0]?.bind (jsonField? · "key") >>= (jsonStringField? · "name")) == some "offsite_corr" &&
        (rows[0]?.bind (jsonStringField? · "standing")) == some "complete") &&
      (jsonField? completeOffFull "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 0 do
    throw <| IO.userError s!"Completed off-site correspondence compact/--full mismatch: compact={completeOffCompact.compress}\nfull={completeOffFull.compress}"
  -- Regression 2c: a root requirement whose prerequisite is a pending review of an off-site
  -- correspondence (with NO endpoint citation) still emits both the relation and `reviewCorrespondence` action once.
  let prereqRootReq : Informal.Realizations.RequirementKey := ⟨.realization revRoot, `rootCheck⟩
  let prereqOffReviewManifest : ManifestFile := {
    nodes := #[
      { mkRow "multi_anchor_root" (some .theorem) none with
        realizations := { realizations := #[{ key := revRoot, slug := "verso", project := "P", language := "verso", role := "statement", standing := .waiting }] } }
    ]
    frontier := {
      relations := #[
        { key := offLink, kind := .correspondence, source := #[offA], target := #[offB], standing := .awaitingReview }
      ]
      requirements := #[
        { key := prereqRootReq, prerequisites := #[offLinkReq], status := .blocked, ordinaryNative := false },
        { key := offLinkReq, prerequisites := #[], status := .pending, ordinaryNative := false }
      ]
      actions := #[
        { action := .reviewCorrespondence offLink offLinkReq, anchors := #[offA, offB] }
      ]
    }
  }
  let direct := VersoBlueprint.Vbp.Navigation.prepare prereqOffReviewManifest
  let some #[viaCheck] := direct.reachableActions? revRoot | throw <| IO.userError "Missing prerequisite review"
  unless viaCheck.action == review && viaCheck.reviewAnchor?.isNone &&
      viaCheck.path.map (·.edgePurpose) == #[.validation, .validation] &&
      viaCheck.path.back?.any (·.target == .requirement offLinkReq) do
    throw <| IO.userError "A direct prerequisite must not invent a relation endpoint"
  let .ok prereqCompact := executeQuery prereqOffReviewManifest ["frontier", "multi_anchor_root"]
    | throw <| IO.userError "Failed to query compact frontier for uncited off-site review prerequisite"
  let .ok prereqFull := executeQuery prereqOffReviewManifest ["frontier", "multi_anchor_root", "--full"]
    | throw <| IO.userError "Failed to query full frontier for uncited off-site review prerequisite"
  for result in #[prereqCompact, prereqFull] do
    unless (jsonArrayField? result "nextActions" >>= (·[0]?) >>= (jsonField? · "label")) == some Json.null do
      throw <| IO.userError "A prerequisite review without an endpoint must not acquire an arbitrary label"
  unless (jsonArrayField? prereqCompact "relations").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "name")) == some "offsite_corr") &&
      (jsonArrayField? prereqCompact "nextActions").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "kind")) == some "review-correspondence") &&
      (jsonArrayField? prereqFull "relations").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonField? · "key") >>= (jsonStringField? · "name")) == some "offsite_corr") &&
      (jsonArrayField? prereqFull "nextActions").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "kind")) == some "review-correspondence") do
    throw <| IO.userError s!"Uncited off-site review prerequisite lost relation or action: compact={prereqCompact.compress}\nfull={prereqFull.compress}"
  -- Regression 3: depth-8 vs depth-80 settled chain and completed root links stay O(1) in compact mode.
  let buildChainManifest (depth : Nat) : ManifestFile := Id.run do
    let rootL := label "chain_root"
    let rootK : Informal.Realizations.RealizationKey := ⟨rootL, `P, `lean, `statement⟩
    let rootProse : Informal.Realizations.RealizationKey := ⟨rootL, `P, `verso, `statement⟩
    let rootCorrKey : Informal.Realizations.TranslationKey := ⟨`P, `root_corr⟩
    let rootCorrLink : Informal.RealizationDisplay.Link := {
      key := rootCorrKey, name := "root-corr", kind := "correspondence",
      source := #[{ key := rootProse, node := "chain_root", slug := "verso" }],
      target := #[{ key := rootK, system := some `lean, node := "chain_root", slug := "lean" }],
      standing := .complete, hasCorrespondenceContract := true,
      coverageResult := some .complete, correspondenceResult := some .complete
    }
    let mut nodes : Array Informal.PreviewManifest.NodeRow := #[
      { mkRow "chain_root" (some .theorem) (some { statement := some .waiting }) with
        realizations := {
          realizations := #[
            { key := rootProse, slug := "verso", project := "P", language := "verso", role := "statement", standing := .linked },
            { key := rootK, slug := "lean", project := "P", language := "lean", system := some `lean, role := "statement", standing := .complete }
          ]
          links := #[rootCorrLink]
        } }
    ]
    let mut uses : Array Informal.Frontier.UseEdge := #[]
    let mut prevKey := rootK
    for i in [1:depth] do
      let nm := s!"chain_done_{i}"
      let k : Informal.Realizations.RealizationKey := ⟨label nm, `P, `lean, `statement⟩
      nodes := nodes.push {
        mkRow nm (some .theorem) (some { statement := some .complete }) with
        realizations := {
          realizations := #[{ key := k, slug := "lean", project := "P", language := "lean", system := some `lean, role := "statement", standing := .complete }]
        }
      }
      uses := uses.push {
        source := prevKey, authoredSelector := .exact k, selectedTargets := #[k],
        edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true
      }
      prevKey := k
    let openLeafK : Informal.Realizations.RealizationKey := ⟨label "chain_open_leaf", `P, `lean, `proof⟩
    let openLeafObj : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `P, "Chain.openLeaf"⟩
    let openLeafReq : Informal.Realizations.RequirementKey := ⟨.declaration openLeafK openLeafObj, `proof⟩
    nodes := nodes.push {
      mkRow "chain_open_leaf" (some .theorem) (some { statement := some .complete, proof := some .unfinished }) with
      realizations := {
        realizations := #[{ key := openLeafK, slug := "lean", project := "P", language := "lean", system := some `lean, role := "proof", standing := .unfinished }]
      }
    }
    uses := uses.push {
      source := prevKey, authoredSelector := .exact openLeafK, selectedTargets := #[openLeafK],
      edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true
    }
    return {
      nodes
      frontier := {
        uses
        requirements := #[{ key := openLeafReq, prerequisites := #[], status := .pending, ordinaryNative := true }]
        actions := #[{ action := .finishNative openLeafReq, anchors := #[openLeafK] }]
      }
    }
  let .ok chain8 := executeQuery (buildChainManifest 8) ["frontier", "chain_root"]
    | throw <| IO.userError "Failed to query compact depth-8 chain"
  let .ok chain80 := executeQuery (buildChainManifest 80) ["frontier", "chain_root"]
    | throw <| IO.userError "Failed to query compact depth-80 chain"
  let .ok chain80Full := executeQuery (buildChainManifest 80) ["frontier", "chain_root", "--full"]
    | throw <| IO.userError "Failed to query full depth-80 chain"
  let actionPath80 := (jsonArrayField? chain80 "nextActions").bind (·[0]?) >>= (jsonArrayField? · "path")
  let actionPath80Full := (jsonArrayField? chain80Full "nextActions").bind (·[0]?) >>= (jsonArrayField? · "path")
  let rootCorrCompact := jsonField? chain80 "target" >>= (jsonField? · "assessment") >>= (jsonField? · "proseCorrespondence")
  let rootCorrFull := jsonField? chain80Full "target" >>= (jsonField? · "assessment") >>= (jsonField? · "proseCorrespondence")
  unless chain80.compress.utf8ByteSize <= chain8.compress.utf8ByteSize + 32 &&
      actionPath80.any (fun steps =>
        steps.size == 3 &&
        (steps[0]?.bind (jsonNatField? · "skippedCompleted")) == some 79) &&
      actionPath80Full.any (·.size == 81) &&
      (rootCorrCompact >>= (jsonArrayField? · "translations")).any Array.isEmpty &&
      (rootCorrCompact >>= (jsonNatField? · "omittedCompletedTranslations")) == some 1 &&
      (rootCorrCompact >>= (jsonBoolField? · "hasVerifiedCorrespondence")) == some true &&
      (rootCorrFull >>= (jsonArrayField? · "translations")).any (·.size == 1) do
    throw <| IO.userError s!"Depth-80 compact chain or root links failed O(1) bound: b8={chain8.compress.utf8ByteSize} b80={chain80.compress.utf8ByteSize} path80={actionPath80} corr={rootCorrCompact}"

private theorem r3Good : True := trivial

@[blueprint "query-evidence-gap" (docstring := false) (autoDeps := false)]
private theorem evidenceGap : True := by sorry

@[blueprint "query-offsite-gap" (docstring := false) (autoDeps := false)]
private theorem evidenceOffsiteGap : True := by sorry

@[blueprint "query-waiting-two" (docstring := false) (autoDeps := false)
    (proofUses := ["query-evidence-gap", "query-offsite-gap"])]
private theorem queryWaitingProof : True := trivial

@[blueprint "query-hop-middle" (docstring := false) (autoDeps := false)
    (proofUses := ["query-offsite-gap"])]
private theorem queryHopMiddle : True := trivial

@[blueprint "query-hop-root" (docstring := false) (autoDeps := false)
    (proofUses := ["query-hop-middle"])]
private theorem queryHopRoot : True := trivial

@[blueprint "query-cycle-a" (docstring := false) (autoDeps := false) (proofUses := ["query-cycle-b"])]
private theorem queryCycleA : True := trivial

@[blueprint "query-cycle-b" (docstring := false) (autoDeps := false) (proofUses := ["query-cycle-a"])]
private theorem queryCycleB : True := trivial

@[blueprint "query-holey" (docstring := false) (autoDeps := false) (proofUses := ["query-evidence-gap"])]
private theorem holeyProof : True := by sorry

@[blueprint "query-reviews" (docstring := false) (autoDeps := false)]
private theorem queryReviewedProof : True := trivial

private def queryFalse : Prop := False

@[blueprint "query-wrong-expected" (docstring := false) (autoDeps := false)]
private theorem queryWrongExpected : True := trivial

run_cmd Lean.Elab.Command.liftCoreM do
  Informal.Realizations.Authoring.configureProject `blueprintFixtures
  Informal.Realizations.Authoring.expectNative `queryFalseGoal
    (label "query-wrong-expected") ``queryFalse
  let proof : Informal.Realizations.RealizationKey := ⟨label "query-complete-proof", `blueprintFixtures, `lean, `proof⟩
  Informal.Realizations.Authoring.stage `queryEditorial {
    requirements := #[{
      key := ⟨.realization proof, `editorialReview⟩
      expected := .review `editorial `reviewer }] }
  Verso.VersoBlueprintTests.Blueprint.Support.stageSameSpelledProofReviews (label "query-reviews")
  Verso.VersoBlueprintTests.Blueprint.Support.stageProofCoverageReview (label "query-quarantined")

open Verso Genre Manual Informal in
#docs (Manual) nativeEvidenceDoc "Persisted native evidence" :=
:::::::
:::theorem "query-mixed-declarations" (lean := "r3Good, No.Such.R3Member") (autoDeps := false)
A checked declaration and a missing sibling.
:::

:::theorem "query-complete-proof" (lean := "r3Good") (autoDeps := false)
A complete proof with one declaration and an unselected editorial review.
:::

:::theorem "query-holey"
A proof with a hole and an unfinished prerequisite.
:::

:::theorem "query-waiting-two"
A checked proof waiting on a local proof and an off-site proof.
:::

:::theorem "query-evidence-gap"
The on-site dependency of the waiting proof.
:::

:::theorem "query-hop-root"
A checked proof with an off-site chain of two prerequisites.
:::

:::theorem "query-cycle-a"
A checked proof with a cyclic validation prerequisite.
:::

:::theorem "query-cycle-b"
The other proof in the cycle.
:::

:::theorem "query-quarantined" (lean := "r3Good") (autoDeps := false)
A checked proof with a review quarantined by the proof-coverage policy.
:::

:::theorem "query-wrong-expected"
Its native proof checks, but the authored expectation fails.
:::

:::theorem "query-context-proof"
The proof compiles in the hierarchical project Review.R5.
:::

:::theorem "query-reviews"
Two selected reviews have the same displayed spelling.
:::

:::theorem "query-missing-declaration" (lean := "No.Such.R3Single") (autoDeps := false)
Its only selected declaration is missing.
:::
:::::::

open Informal VersoBlueprintTests.Blueprint.Support in
private def nativeEvidenceModel : RenderModel := default_formalization_model%

open Verso Genre Manual Informal VersoBlueprintTests.Blueprint.Support in
#eval show IO Unit from do
  let plain := nativeEvidenceDoc.toPart
  let graphed := { plain with subParts := plain.subParts ++ catalogGraphDoc.toPart.subParts }
  for doc in #[plain, graphed] do
    let site ← freshVbpFixtureRoot
    let config : RenderConfig := { destination := site, emitHtmlSingle := .no, features := {} }
    let (messages, code) ← IO.FS.withIsolatedStreams <|
      PreviewManifest.blueprintMainWithPreviewData doc [] (by exact extension_impls%) (config := config) (model := nativeEvidenceModel)
    unless code == 0 do throw <| IO.userError s!"Could not generate the native evidence fixture: {messages}"
    let manifest ← VersoBlueprint.Vbp.readManifestForSite site
    let readCard (node : String) (role : Name) (standing : Validation.Standing) := do
      let some card := (manifest.findNodeRow? node).bind fun row =>
        row.realizations.realizations.find? (fun card =>
          card.key.format == `lean && card.key.role == role && card.standing == standing)
        | throw <| IO.userError s!"Missing {role} card with standing {standing.wireName} on {node}"
      return card
    let mixed ← readCard "query-mixed-declarations" `statement .missing
    let complete ← readCard "query-complete-proof" `proof .complete
    let wrong ← readCard "query-wrong-expected" `proof .unfinished
    let single ← readCard "query-missing-declaration" `statement .missing
    let holey ← readCard "query-holey" `proof .unfinished
    let quarantined ← readCard "query-quarantined" `proof .waiting
    let waiting ← readCard "query-waiting-two" `proof .waiting
    let cycle ← readCard "query-cycle-a" `proof .waiting
    let hop ← readCard "query-hop-root" `proof .waiting
    unless (manifest.findNodeRow? "query-hop-middle").isNone do
      throw <| IO.userError "The middle proof must be off-site"
    let some twoCauseReq := waiting.requirements.find? (·.ref.key.name == `proof)
      | throw <| IO.userError "Missing the proof with two waiting causes"
    let causeLabels := #["query-evidence-gap", "query-offsite-gap"]
    unless twoCauseReq.waitsOn.size == 2 &&
        causeLabels.all (fun label => twoCauseReq.waitsOn.any (·.node == label)) &&
        (manifest.findNodeRow? "query-offsite-gap").isNone do
      throw <| IO.userError s!"Fixture lost a proof prerequisite or its off-site placement: {repr twoCauseReq.waitsOn}"
    unless cycle.requirements.any (fun req => req.inCycle && req.waitsOn.any (·.node == "query-cycle-b")) do
      throw <| IO.userError "The cyclic proof lost its exact wait"
    let coverageCode := Realizations.DiagnosticCode.proofCoverageCorrespondenceDisallowed
    unless quarantined.reasons.any (·.code == coverageCode) do
      throw <| IO.userError "Fresh publication lost the quarantined proof-coverage review"
    let contextCard ← readCard "query-context-proof" `proof .complete
    let reviewedCard ← readCard "query-reviews" `proof .awaitingReview
    let reviewKeys := Verso.VersoBlueprintTests.Blueprint.Support.sameSpelledProofReviews reviewedCard.key
    unless contextCard.key.origin == `Review.R5 && contextCard.project == "Review.R5" &&
        reviewKeys.all (fun key =>
          reviewedCard.requirements.any (fun req => req.ref.key == key && req.name == "editorial.review")) do
      throw <| IO.userError "CLI fixture lost a lossless project or review identity"
    let frontier := manifest.frontier
    unless frontier.requirements.any (fun row => row.key == ⟨.realization complete.key, `editorialReview⟩ &&
        row.status == .pending) &&
        frontier.requirements.any (fun row =>
          row.ordinaryNative && row.key.subject.realization? == some holey.key && row.status == .blocked) &&
        holey.requirements.any (fun req => req.name == "proof" && req.localStatus != .complete) do
      throw <| IO.userError "CLI fixture lost the editorial review or the failed local proof check"
    let missingMember := "No.Such.R3Member"
    let missingSingle := "No.Such.R3Single"
    let #[checkedDecl] := complete.declarations
      | throw <| IO.userError "Expected exactly one declared name on the complete proof card"
    unless mixed.declarations.contains missingMember && mixed.declarations.size == 2 &&
        single.declarations == #[missingSingle] &&
        wrong.requirements.any (fun req => req.name == "expectedProof" && req.localStatus != .complete) do
      throw <| IO.userError "Native evidence fixture lost the missing declarations or failed expectation"
    let cli (command : List String → IO UInt32) (args : List String) :=
      IO.FS.withIsolatedStreams (command (["--site", site.toString] ++ args))
    let (control, controlCode) ← cli VersoBlueprint.Vbp.Main.check []
    unless controlCode == 0 do throw <| IO.userError s!"CLI rejected valid native evidence: {control}"
    let (whyOut, whyCode) ← cli VersoBlueprint.Vbp.Main.query ["why-not-complete", "query-reviews"]
    let why ← IO.ofExcept (Json.parse whyOut)
    unless whyCode == 0 && (jsonArrayField? why "explanations").any (·.any (fun explanation =>
        (jsonArrayField? explanation "blocking").any (fun rows =>
          rows.size == 2 && reviewKeys.all (fun key => rows.any fun row =>
            ((row.getObjVal? "ref" >>= (·.getObjValAs? Realizations.RequirementKey "key")).toOption == some key) &&
            jsonStringField? row "name" == some "editorial.review")))) do
      throw <| IO.userError s!"CLI collapsed the two review keys: {whyOut}"
    let (causesOut, causesCode) ← cli VersoBlueprint.Vbp.Main.query ["why-not-complete", "query-waiting-two"]
    let causes ← IO.ofExcept (Json.parse causesOut)
    unless causesCode == 0 && (jsonArrayField? causes "explanations").any (·.any (fun why =>
        (jsonArrayField? why "causes").any (fun refs =>
          refs.size == 2 && twoCauseReq.waitsOn.all (fun wait => refs.any (fun cause =>
            ((cause.getObjVal? "ref" >>= (·.getObjValAs? Realizations.RequirementKey "key")).toOption == some wait.key)))))) do
      throw <| IO.userError s!"CLI lost one of its two typed proof causes: {causesOut}"
    let (hopOut, hopCode) ← cli VersoBlueprint.Vbp.Main.query ["why-not-complete", "query-hop-root"]
    let explanations ← IO.ofExcept (Json.parse hopOut >>= (·.getObjValAs? (Array RealizationDisplay.Explanation) "explanations"))
    unless hopCode == 0 && explanations.any (fun why => why.name == hop.slug &&
        why.causes.map (·.ref.node) == #["query-offsite-gap"] &&
        why.start.map (·.node) == some "query-offsite-gap") do
      throw <| IO.userError s!"CLI did not retain the final off-site cause: {hopOut}"

end Verso.VersoBlueprintTests.Vbp
