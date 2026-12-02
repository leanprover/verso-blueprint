import VersoBlueprint.Vbp
import VersoBlueprint.VbpMain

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

private def finishedGraph (key : String) (nodes : Array NodeData) : GraphData :=
  ({ nodes } : GraphModel).finish key {}

private def withNodeRows (file : ManifestFile)
    (assessmentFor : Name → Option Informal.Realizations.NodeAssessment := fun _ => none) : ManifestFile :=
  { file with nodes := Informal.PreviewManifest.collectNodeRows file.previews assessmentFor }

private def metadataAssessment (name : Name) : Option Informal.Realizations.NodeAssessment :=
  if name == label "zeta_statement" then some { hasNativeDeclarations := true, statementDependenciesComplete := true }
  else if name == label "proof_statement" then some {
    hasNativeDeclarations := true, nativeStatementComplete := true, hasNativeBodyRequirement := true
    proofRoleComplete := some false, proofDependenciesComplete := true }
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
    { key := "informal:relation_source:statement", html := "<div>relation source</div>" }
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
    { key := "informal:group_member:statement", html := "<div>group member</div>" },
    { key := "informal:group_peer:statement", html := "<div>group peer</div>" }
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
    { key := "informal:group_peer:statement", html := "<div>group peer</div>" }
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
    { key := "informal:relation_source:statement", html := "<div>relation source</div>" },
    { key := "informal:cache_only_relation:statement", html := "<div>cache only</div>" }
  ]
}

private def sampleGraphReferenceManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := Informal.PreviewManifest.externalMarkupEntryKey (label "semantic_graph_target")
      targetKind := .externalMarkup
      label := label "semantic_graph_target"
      facet := .statement
      kind := some .theorem
      title := "Semantic graph target"
    }
  ]
  graphs := #[finishedGraph "graph-fixture" #[
    {
      label := label "semantic_graph_target"
      title := "Semantic graph target"
      displayLabel := "Semantic graph target"
      previewKey :=
        Informal.PreviewKey.ofString?
          (Informal.PreviewManifest.externalMarkupEntryKey (label "semantic_graph_target"))
      visual := { fillcolor := "#ffffff" }
    },
    {
      label := label "cache_only_graph"
      title := "Cache-only graph target"
      displayLabel := "Cache-only graph target"
      previewKey := Informal.PreviewKey.ofString? "informal:cache_only_graph:statement"
      visual := { fillcolor := "#ffffff" }
    }
  ]]
}

private def sampleGraphReferenceCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:cache_only_graph:statement", html := "<div>cache only graph</div>" }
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
  graphs := #[finishedGraph "reference-finalization" #[
      {
        label := label "valid_target"
        title := "Valid target"
        displayLabel := "Valid target"
        previewKey := Informal.PreviewKey.ofString? "informal:valid_target:statement"
        visual := { fillcolor := "#ffffff" }
      },
      {
        label := label "cache_only_target"
        title := "Cache-only target"
        displayLabel := "Cache-only target"
        previewKey := Informal.PreviewKey.ofString? "informal:cache_only_target:statement"
        visual := { fillcolor := "#ffffff" }
      },
      {
        label := label "missing_cache_target"
        title := "Missing-cache target"
        displayLabel := "Missing-cache target"
        previewKey := Informal.PreviewKey.ofString? "informal:missing_cache_target:statement"
        visual := { fillcolor := "#ffffff" }
      }
    ]]
}

private def sampleUnfinalizedReferenceCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:reference_source:statement", html := "<div>reference source</div>" },
    { key := "informal:valid_target:statement", html := "<div>valid target</div>" },
    { key := "informal:cache_only_target:statement", html := "<div>cache only target</div>" },
    { key := "lean:Valid", html := "<pre>Valid</pre>" }
  ]
}

private def sampleCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:addition_spec:statement", html := "<div>addition spec</div>" },
    { key := "informal:addition_assoc:statement", html := "<div>addition assoc</div>" },
    { key := "lean:Nat.add_assoc", html := "<pre>Nat.add_assoc</pre>" }
  ]
}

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
  graphs := #[finishedGraph "metadata-status" #[
      {
        label := label "zeta_statement"
        title := "Zeta"
        displayLabel := "Zeta"
        kind := some .definition
        actionableStage := some "statement"
        statementStatus := .ready
        proofStatus := .none
        visual := { fillcolor := "#ffffff" }
      },
      {
        label := label "alpha_statement"
        title := "Alpha"
        displayLabel := "Alpha"
        kind := some .definition
        statementStatus := .blocked
        visual := { fillcolor := "#ffffff" }
      },
      {
        label := label "proof_statement"
        title := "Proof statement"
        displayLabel := "Proof statement"
        kind := some .theorem
        actionableStage := some "proof"
        statementStatus := .formalized
        proofStatus := .incomplete
        visual := { fillcolor := "#ffffff" }
      }
    ]]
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
  let check (statement proof : Informal.Data.ProvedStatus)
      (nativeStatementComplete nativeBodyComplete requiredComplete : Bool)
      (kind : Informal.Data.NodeKind := .theorem) : Bool :=
    let statementSource : Informal.BlockCodeData := { externalDecls := #[{
      (Informal.Data.ExternalRef.ofName `truthDecl) with kind, provedStatus := some statement }] }
    let proofSource : Informal.BlockCodeData := { literateDeclarations := { definedTheorems := #[{
      kind := .thm
      name := `truthDecl, provedStatus := proof }] } }
    let source := statementSource.append proofSource
    let assessment : Informal.Realizations.NodeAssessment := {
      hasNativeDeclarations := true
      hasNativeBodyRequirement := true
      nativeStatementComplete
      nativeBodyComplete
      requiredComplete
      hasAxiomLike := false
      selectedLeanUseCount := 1
      statementDependenciesComplete := true
      proofDependenciesComplete := false
      details := Json.mkObj [
        ("fixture", Json.str "MOCK: transport only; not provider success"),
        ("assessment", Json.mkObj [("fixture", Json.str "MOCK")]),
        ("uses", Json.arr #[]),
        ("sourceDiagnostics", Json.arr #[])] }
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
        match jsonField? validation "details" with
        | some details =>
          let checks := #[
            jsonStringField? json "asOf" == some "captured-build",
            jsonBoolField? validation "captured" == some true,
            jsonBoolField? validation "hasNativeDeclarations" == some true,
            jsonBoolField? validation "hasAxiomLike" == some false,
            jsonBoolField? validation "nativeStatementComplete" == some nativeStatementComplete,
            jsonBoolField? validation "nativeBodyComplete" == some nativeBodyComplete,
            jsonBoolField? validation "requiredComplete" == some requiredComplete,
            (jsonField? validation "selectedLeanUseCount") == some (toJson (1 : Nat)),
            (jsonField? details "assessment").isSome,
            jsonStringField? details "fixture" == some "MOCK: transport only; not provider success",
            (jsonField? details "uses").isSome,
            (jsonField? details "sourceDiagnostics").isSome,
            rows.size == 2, rows.all (fun row =>
              (jsonField? row "sourceSnapshotStatus").isSome && (jsonField? row "status").isNone),
            (match heading.statusMark with
             | some mark =>
                 let complete := (if kind.isTheoremLike then nativeBodyComplete else nativeStatementComplete) &&
                   requiredComplete
                 mark.title.contains "Selected Lean prerequisites unfinished" &&
                   (mark.classSuffix, mark.symbol) ==
                     (if complete then ("proved", "✓")
                      -- Own code checks while a requirement is open: its own mark.
                      else if nativeStatementComplete && nativeBodyComplete then ("requirements_open", "◐")
                      else ("warning", "⚠"))
             | none => false),
            (match heading.statusMark with
             | some mark => mark.title.contains "Native statement: passed" == nativeStatementComplete
             | none => false),
            (match heading.statusMark with
             | some mark => mark.title.contains "Native body: passed" == nativeBodyComplete
             | none => false),
            (match heading.statusMark with
             | some mark => mark.title.contains "Native Lean requirements: complete" == requiredComplete
             | none => false),
            jsonArrayHasStringField rows "facet" "statement",
            jsonArrayHasStringField rows "facet" "proof"]
          checks.all id
        | none => false
      | _, _ => false
  let sourceSaysComplete := check .proved .proved true true false
  let nativeProofUnfinished := check .proved .proved true false false
  let nativeProofOnly := check .proved .proved false true false
  let validationComplete := check .proved .proved true true true
  let definitionUsesStatementCheck := check .proved .proved true true false .definition
  sourceSaysComplete && nativeProofUnfinished && nativeProofOnly && validationComplete &&
    definitionUsesStatementCheck &&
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
  let proofRef : RequirementRef :=
    { node := "addition_assoc", kind := "declaration", subject := "lean.proof", declaration := "assoc", name := "proof" }
  let specRef : RequirementRef :=
    { node := "addition_spec", kind := "declaration", subject := "lean.proof", declaration := "spec", name := "proof" }
  let proof : Requirement :=
    { ref := proofRef, name := "proof", kind := "check", status := "blocked", localStatus := "complete",
      waitsOn := #[specRef] }
  let spec : Requirement :=
    { ref := specRef, name := "proof", kind := "check", status := "pending", localStatus := "pending",
      reasons := #[{ code := "check-not-passed", message := "Lean found sorry in its proof." }] }
  let realization : Realization :=
    { slug := "lean.proof", language := "lean", project := "P", role := "proof", status := "blocked",
      localComplete := true, requirements := #[proof] }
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
        (explanation.getObjValAs? Bool "localComplete").toOption == some true &&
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

private def graphNodePreviewKeys
    (nodes : Array Informal.Graph.NodeData) : Array (String × Option String) :=
  nodes.map fun node =>
    (Informal.PreviewManifest.labelString node.label, previewKeyValue? node.previewKey)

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
    sampleManifest.graphs.isEmpty && sampleManifest.workQueueItems.isEmpty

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
    let items := sampleMetadataManifest.workQueueItems
    items.map (fun item => (item.node.label, item.nextStep)) ==
        #[(label "zeta_statement", "statement"), (label "proof_statement", "proof")]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let fixture := sampleMetadataManifest
    let noGraph := { fixture with graphs := #[] }
    let duplicate := { fixture.previews[0]! with key := "external:zeta", targetKind := .externalMarkup }
    let duplicateResource := withNodeRows { noGraph with previews := noGraph.previews.push duplicate } metadataAssessment
    let result (file : ManifestFile) := file.workQueueItems.map fun item => (item.node.label, item.nextStep)
    result fixture == result noGraph && result noGraph == result duplicateResource &&
      duplicateResource.nodeEntries.size == noGraph.nodeEntries.size &&
      result noGraph == #[(label "zeta_statement", "statement"), (label "proof_statement", "proof")]

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let artifacts := persistedFiles sampleUnfinalizedReferenceManifest sampleUnfinalizedReferenceCache
    let index := Informal.PreviewManifest.PreviewArtifactIndex.ofPersistedFiles artifacts
    let finalized := artifacts.manifest.finalizePreviewReferences index
    match finalized.findEntry? "informal:reference_source:statement",
        finalized.graphs.find? (fun graph => graph.key == "reference-finalization") with
    | some source, some graph =>
        let expectedRelatedKeys := #[
          ("valid_target", some "informal:valid_target:statement"),
          ("cache_only_target", none),
          ("missing_cache_target", none)
        ]
        let groupKeys :=
          match finalized.groupForEntry? source with
          | some group => relatedPreviewKeys group.entries
          | none => #[]
        let variantKeys :=
          match graph.variants[0]? with
          | some variant => variant.previewKeyByNodeId
          | none => #[]
        source.leanCodePreviewKeys == #["lean:Valid"] &&
          relatedPreviewKeys source.uses == expectedRelatedKeys &&
          relatedPreviewKeys source.usedBy == expectedRelatedKeys &&
          groupKeys == expectedRelatedKeys &&
          graphNodePreviewKeys graph.nodes == expectedRelatedKeys &&
          variantKeys == #[(graphNodeSvgId (label "valid_target"),
            "informal:valid_target:statement")]
    | _, _ => false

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
        if entry.key == target then { entry with html := body } else entry }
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
  let orphan := persistedFiles {} { entries := #[{ key := "orphan", html := " " }] }
  unless (VersoBlueprint.Vbp.checkGeneratedData orphan).contains
      "empty HTML cache body for key orphan" do
    throw <| IO.userError "Audit ignored an unreferenced blank cache body"
  for body in #["<span></span>", " body ", String.singleton (Char.ofNat 0x200B)] do
    let artifacts := persistedFiles sampleUnfinalizedReferenceManifest
      { entries := #[{ key := target, html := body }] }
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
  ("labels", ["labels"]),
  ("node <label>", ["node", "addition_assoc"]),
  ("status <label>", ["status", "addition_assoc"]),
  ("realizations <label>", ["realizations", "addition_assoc"]),
  ("why-not-complete <label>", ["why-not-complete", "addition_assoc"]),
  ("uses <label>", ["uses", "addition_assoc"]),
  ("used-by <label>", ["used-by", "addition_assoc"]),
  ("group <label>", ["group", "addition_assoc"]),
  ("owners", ["owners"]),
  ("tags", ["tags"]),
  ("work-queue", ["work-queue"]),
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
                  jsonStringField? proofEntry "nextStep" == some "proof" &&
                  jsonStringField? proofEntry "statementStatus" == some "formalized" &&
                  jsonStringField? proofEntry "proofStatus" == some "Lean code incomplete"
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
            jsonHasApiStability json &&
              jsonArrayHasStringField labels "label" "addition_spec" &&
              jsonArrayHasStringField labels "authoredLabel" "addition_spec" &&
              jsonArrayHasStringField labels "label" "addition_assoc" &&
              jsonArrayHasStringField labels "authoredLabel" "addition_assoc" &&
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
            jsonHasApiStability json &&
              jsonArrayHasStringField labels "label" "external_bodyless" &&
              jsonArrayHasStringField labels "authoredLabel" "external_bodyless" &&
              !jsonArrayHasStringField labels "label" "Nat.add_assoc"
        | none => false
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

/- An unadvertised inert code-only shell is valid with no code keys. -/
/-- info: true -/
#guard_msgs in
#eval
  let key := "informal:code_shell:statement"
  let entry : Informal.PreviewManifest.Entry := {
    key, targetKind := .block, label := label "code_shell", facet := .statement
    title := "Code shell", codeOnlyPreview := true }
  let cache : HtmlCacheFile := { entries := #[{ key, html := "<span></span>" }] }
  let check (keys : Array String) := VersoBlueprint.Vbp.checkGeneratedData <|
    persistedFiles (withNodeRows { previews := #[{ entry with leanCodePreviewKeys := keys }] }) cache
  (check #[]).isEmpty &&
    check #[key] == #[s!"self-referential Lean preview key on {key}"]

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
        err.contains "missing HTML cache entry" &&
          err.contains "informal:cache_only_relation:statement")

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let errors := VersoBlueprint.Vbp.checkGeneratedData <|
      persistedFiles sampleGraphReferenceManifest sampleGraphReferenceCache
    errors.any (fun err =>
      err.contains "missing HTML cache entry for graph graph-fixture node semantic_graph_target" &&
        err.contains (Informal.PreviewManifest.externalMarkupEntryKey (label "semantic_graph_target"))) &&
    errors.any (fun err =>
        err.contains "missing manifest entry for graph graph-fixture node cache_only_graph" &&
          err.contains "informal:cache_only_graph:statement") &&
      !errors.any (fun err =>
        err.contains "missing HTML cache entry for graph graph-fixture node cache_only_graph" &&
          err.contains "informal:cache_only_graph:statement")

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let entry := sampleManifest.previews[0]!
    let cacheEntry := sampleCache.entries[0]!
    -- Even byte-identical duplicates violate the unique-key artifact contract.
    let manifestCopies := #[entry, { entry with title := "conflicting title" }]
    let cacheCopies := #[cacheEntry, { cacheEntry with html := "<p>conflicting body</p>" }]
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
      { sampleCache with entries := sampleCache.entries.push { cacheEntry with html := " " } })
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
  writeRawManifestOnlySite site (toJson sampleGraphReferenceManifest)
  let strictManifest ← VersoBlueprint.Vbp.readManifestForSite site
  let queryManifest ← VersoBlueprint.Vbp.readManifestForQuery site
  pure <|
    strictManifest.graphs.size == 1 && queryManifest.graphs.isEmpty &&
      queryManifest.nodes.map Informal.PreviewManifest.NodeRow.label ==
        strictManifest.nodes.map Informal.PreviewManifest.NodeRow.label &&
      queryManifest.previews.map Informal.PreviewManifest.Entry.key ==
        strictManifest.previews.map Informal.PreviewManifest.Entry.key

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  let malformedGraphManifest :=
    (toJson sampleManifest).setObjVal! "graphs" (Json.arr #[Json.str "malformed"])
  writeRawManifestOnlySite site malformedGraphManifest
  let manifest ← VersoBlueprint.Vbp.readManifestForQuery site
  let strictRejected ←
    try
      let _ ← VersoBlueprint.Vbp.readManifestForSite site
      pure false
    catch _ =>
      pure true
  pure <|
    manifest.previews.size == sampleManifest.previews.size && manifest.graphs.isEmpty &&
      strictRejected && (executeQuery manifest ["work-queue"]).isOk

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  let staleManifestJson := Json.mkObj [
    ("previews", Json.arr #[]),
    ("graphs", Json.arr #[]),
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
    ("graphs", Json.arr #[]),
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

open Verso Genre Manual Informal in
#docs (Manual) resourceFreeDoc "Included node catalog" :=
:::::::
:::theorem "query-bodyless"
:::

:::theorem "query-actionable" (lean := "MissingQueryWitness")
This theorem needs a native statement.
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
  for (doc, hasGraph) in #[(plain, false), (graphed, true)] do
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
        manifest.graphs.any (fun graph => graph.nodes.any (·.label == row.label)) == hasGraph &&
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
    let items := (jsonArrayField? queue "entries").getD #[]
    unless jsonArrayField? labels "labels" |>.any (fun rows => rows.size == 2 &&
        jsonArrayHasStringField rows "label" "query-bodyless") do
      throw <| IO.userError s!"Included occurrence is missing from labels: {labels}"
    unless jsonNatField? stats "statements" == some 2 && jsonField? node "key" == some .null &&
        jsonField? node "facet" == some .null && jsonStringField? node "href" == row.bodyless.bind (·.href) &&
        (jsonField? status "validation").any (fun validation => jsonBoolField? validation "captured" == some true) do
      throw <| IO.userError s!"Included occurrence is missing from stats, node details, or captured status: {stats} {node} {status}"
    unless items.any (fun item => jsonStringField? item "label" == some "query-actionable" &&
        jsonStringField? item "nextStep" == some "statement" &&
        jsonStringField? item "proofStatus" == some "no proof status") do
      throw <| IO.userError s!"Captured statement work is absent from the queue: {queue}"
    queues := queues.push queue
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

end Verso.VersoBlueprintTests.Vbp
