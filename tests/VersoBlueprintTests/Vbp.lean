import VersoBlueprint.Attribute
import VersoBlueprint.Informal.Code
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Vbp
import VersoBlueprint.VbpMain
import VersoBlueprintTests.BlueprintRealizations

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
      (Informal.Data.ExternalRef.ofName `truthDecl) with
        kind := if kind == .definition then .defn else .thm, provedStatus := some statement }] }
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
  ("labels [--state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]", ["labels"]),
  ("node <label>", ["node", "addition_assoc"]),
  ("node-compact <label>", ["node-compact", "addition_assoc"]),
  ("status <label>", ["status", "addition_assoc"]),
  ("frontier <label>", ["frontier", "addition_assoc"]),
  ("realizations <label>", ["realizations", "addition_assoc"]),
  ("why-not-complete <label>", ["why-not-complete", "addition_assoc"]),
  ("uses <label>", ["uses", "addition_assoc"]),
  ("used-by <label>", ["used-by", "addition_assoc"]),
  ("group <label>", ["group", "addition_assoc"]),
  ("owners", ["owners"]),
  ("tags", ["tags"]),
  ("work-queue", ["work-queue"]),
  ("prose-backlog", ["prose-backlog"]),
  ("diagnostics", ["diagnostics"]),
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
    let backlog ← query ["prose-backlog"]
    let frontierBodyless ← query ["frontier", "query-bodyless"]
    let compactActionable ← query ["node-compact", "query-actionable"]
    let items := (jsonArrayField? queue "entries").getD #[]
    let backlogItems := (jsonArrayField? backlog "entries").getD #[]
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
    unless jsonStringField? backlog "asOf" == some "captured-build" &&
        jsonNatField? backlog "uncapturedNodeCount" == some 0 &&
        backlogItems.any (fun item => jsonStringField? item "label" == some "query-bodyless" &&
          jsonBoolField? item "readyForFormalization" == some true) &&
        !backlogItems.any (fun item => jsonStringField? item "label" == some "query-actionable") do
      throw <| IO.userError s!"Live prose-backlog disagreed with captured nodes: {backlog}"
    unless jsonStringField? frontierBodyless "asOf" == some "captured-build" &&
        (jsonField? frontierBodyless "target" >>= (jsonField? · "assessment") >>= (jsonStringField? · "state")) ==
          some "prose-only" &&
        (jsonArrayField? frontierBodyless "nextActions").any (fun actions =>
          actions.any (fun act => jsonStringField? act "kind" == some "formalize-prose" &&
            jsonStringField? act "label" == some "query-bodyless")) do
      throw <| IO.userError s!"Live frontier for prose-only node was unexpected: {frontierBodyless}"
    unless jsonStringField? compactActionable "label" == some "query-actionable" &&
        (jsonField? compactActionable "codeData").isNone &&
        (jsonField? compactActionable "group").isNone &&
        (jsonField? compactActionable "status" >>= (jsonStringField? · "actionableStage")) == some "statement" do
      throw <| IO.userError s!"Live node-compact disagreed with captured node: {compactActionable}"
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

private def reportedDocumentJson (format : Name) : Json :=
  toJson ({ key := ⟨⟨none, `P⟩, "statement"⟩, format } :
    Informal.Realizations.DocumentRequest)

private def ordinaryFixtureKey (node : String) (role : Name) : Informal.Realizations.RealizationKey :=
  ⟨label node, `blueprintFixtures, `lean, role⟩

private def ordinaryFixtureContext : Informal.Realizations.Context := .forSystem `lean `P

private def fixtureRealizationJson (key : Informal.Realizations.RealizationKey)
    (context : Informal.Realizations.Context) (status : String) (localComplete : Bool)
    (documents : Array Json := #[]) : Json :=
  let ordinary := context.system == some `lean
  let value : Informal.Realizations.Realization := {
    key, context }
  Json.mkObj [
    ("value", toJson value), ("ordinaryNative", toJson ordinary), ("declarations", Json.arr #[]),
    ("documents", Json.arr documents),
    ("result", Json.mkObj [("status", Json.str status), ("localComplete", Json.bool localComplete)])]

private def ordinaryFixtureModel (node : String) (role : Name) (status : String := "unassessed")
    (localComplete : Bool := false) : Json :=
  fixtureRealizationJson (ordinaryFixtureKey node role) ordinaryFixtureContext status localComplete

private def ordinaryFixtureRequirement (node : String) (role : Name) : Informal.Validation.Requirement :=
  let key := ordinaryFixtureKey node role
  let object : Informal.Realizations.ObjectKey := ⟨ordinaryFixtureContext, node⟩
  let validator := if role == `statement then Informal.Validation.NativeLean.statementValidator
    else Informal.Validation.NativeLean.bodyValidator
  { key := ⟨.declaration key object, role⟩, expected := .check validator, coverage := .dependencyClosure }

-- Frontier, prose-backlog, and node-compact regression tests covering FIR's
-- authored-frontier case, Sphere Packing's prose-awaiting-formalization backlog,
-- local-failure-with-empty-blockedBy (F5), diamond cycles, and uncaptured nodes.
private def frontierRegressionManifest : ManifestFile :=
  let versoUnassessedDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[
        Json.mkObj [
          ("value", Json.mkObj [
            ("key", Json.mkObj [("node", Json.str "nat_add_preservation_of_lowering"), ("origin", Json.str "blueprintFixtures"), ("format", Json.str "verso"), ("role", Json.str "statement")]),
            ("context", Json.mkObj [("system", Json.null), ("project", Json.str "FIR")])]),
          ("documents", Json.arr #[reportedDocumentJson `verso]),
          ("ordinaryNative", Json.bool false),
          ("result", Json.mkObj [("status", Json.str "unassessed"), ("localComplete", Json.bool false)])]
      ]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[])]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let localFailEmptyBlockedByDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "local_fail_no_blocked_by" `proof]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[
        Json.mkObj [
          ("value", toJson (ordinaryFixtureRequirement "local_fail_no_blocked_by" `proof)),
          ("localResult", Json.mkObj [
            ("status", Json.str "blocked"),
            ("localComplete", Json.bool false),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[Json.mkObj [("code", Json.str "validation-unavailable")]])]),
          ("result", Json.mkObj [
            ("status", Json.str "blocked"),
            ("localComplete", Json.bool false),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[Json.mkObj [("code", Json.str "validation-unavailable")]])])]
      ])]),
    ("nativeLocalSummary", Json.mkObj [
      ("ordinaryNativeRequirements", Json.arr #[toJson (ordinaryFixtureRequirement "local_fail_no_blocked_by" `proof).key])
    ]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let blockedOnProseDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "validated_return" `proof]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[
        Json.mkObj [
          ("value", toJson (ordinaryFixtureRequirement "validated_return" `proof)),
          ("localResult", Json.mkObj [
            ("status", Json.str "complete"),
            ("localComplete", Json.bool true),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[])]),
          ("result", Json.mkObj [
            ("status", Json.str "blocked"),
            ("localComplete", Json.bool true),
            ("blockedBy", Json.arr #[toJson (ordinaryFixtureRequirement "external_spec" `proof).key]),
            ("diagnostics", Json.arr #[])])]
      ])]),
    ("nativeLocalSummary", Json.mkObj [
      ("ordinaryNativeRequirements", Json.arr #[toJson (ordinaryFixtureRequirement "validated_return" `proof).key])
    ]),
    ("uses", Json.arr #[
      Json.mkObj [
        ("source", toJson (label "validated_return")),
        ("sourceOrigin", toJson `blueprintFixtures),
        ("sourceContext", toJson ordinaryFixtureContext),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", Json.str "proof"),
        ("reference", Json.mkObj [("label", Json.str "nat_add_supported_lowering"), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool true),
        ("selection", Json.mkObj [("error", Json.mkObj [
          ("code", Json.str "missing-native-contract"),
          ("subject", Json.str "nat_add_supported_lowering"),
          ("message", Json.str "Target has no native contract")])])],
      Json.mkObj [
        ("source", toJson (label "validated_return")),
        ("sourceOrigin", toJson `blueprintFixtures),
        ("sourceContext", toJson ordinaryFixtureContext),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", Json.str "proof"),
        ("reference", Json.mkObj [("label", Json.str "missing_target_node"), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool true),
        ("selection", Json.mkObj [("error", Json.mkObj [
          ("code", Json.str "missing-target"),
          ("subject", Json.str "missing_target_node"),
          ("message", Json.str "Unknown blueprint label")])])]
    ]),
    ("sourceDiagnostics", Json.arr #[])]
  let renderedExternal : Informal.Data.ExternalRef := {
    written := `FIR.NatAdd.preservation
    canonical := `FIR.NatAdd.preservation
    kind := .thm
    present := true
    provenance := .inWorkspace `FIR.NatAdd "FIR/NatAdd.lean"
    range? := some { pos := ⟨10, 0⟩, charUtf16 := 0, endPos := ⟨25, 2⟩, endCharUtf16 := 2 }
  }
  let assessmentFor (name : Name) : Option Informal.Realizations.NodeAssessment :=
    if name == label "nat_add_compiler_preservation" ||
        name == label "nat_add_supported_lowering" ||
        name == label "nat_add_canonical_type_recognition" ||
        name == label "nat_add_cache_collector_empty" then
      some { hasNativeDeclarations := false, details := versoUnassessedDetails }
    else if name == label "nat_add_preservation_of_lowering" then
      some {
        hasNativeDeclarations := true
        nativeStatementComplete := true
        hasNativeBodyRequirement := true
        nativeBodyComplete := true
        proofRoleComplete := some true
        requiredComplete := true
        statementDependenciesComplete := true
        proofDependenciesComplete := true
        details := versoUnassessedDetails
      }
    else if name == label "validated_return" then
      some {
        hasNativeDeclarations := true
        nativeStatementComplete := true
        hasNativeBodyRequirement := true
        nativeBodyComplete := true
        proofRoleComplete := some true
        requiredComplete := false
        selectedLeanUseCount := 2
        statementDependenciesComplete := true
        proofDependenciesComplete := false
        details := blockedOnProseDetails
      }
    else if name == label "admission_closure" then
      some {
        hasNativeDeclarations := true
        nativeStatementComplete := true
        hasNativeBodyRequirement := true
        nativeBodyComplete := true
        proofRoleComplete := some true
        requiredComplete := false
        selectedLeanUseCount := 1
        statementDependenciesComplete := true
        proofDependenciesComplete := false
      }
    else if name == label "external_spec" then
      some {
        hasNativeDeclarations := true
        nativeStatementComplete := true
        hasNativeBodyRequirement := true
        nativeBodyComplete := false
        proofRoleComplete := some false
        requiredComplete := false
        statementDependenciesComplete := true
        proofDependenciesComplete := true
      }
    else if name == label "local_fail_no_blocked_by" then
      some {
        hasNativeDeclarations := true
        nativeStatementComplete := true
        hasNativeBodyRequirement := true
        nativeBodyComplete := false
        proofRoleComplete := some false
        requiredComplete := false
        statementDependenciesComplete := true
        proofDependenciesComplete := false
        details := localFailEmptyBlockedByDetails
      }
    else if name == label "cyc_root" || name == label "cyc_b" || name == label "cyc_c" || name == label "cyc_d" then
      some { hasNativeDeclarations := false }
    else
      none
  withNodeRows {
    previews := #[
      {
        key := "informal:nat_add_compiler_preservation:statement"
        targetKind := .block
        label := label "nat_add_compiler_preservation"
        facet := .statement
        kind := some .theorem
        title := "Nat.add compiler preservation"
        href := some "nat-add/#nat_add_compiler_preservation"
        owner := some (label "alice")
        ownerDisplayName := some "Alice"
        priority := some "P0"
        effort := some "large"
        tags := #["nat-add", "compiler"]
        prUrl := some "https://example.org/pr/10"
        issueUrl := some "https://example.org/issues/476"
        issueNumber := some 476
        statementUses := #[
          { label := label "nat_add_supported_lowering" },
          { label := label "nat_add_canonical_type_recognition" },
          { label := label "nat_add_cache_collector_empty" }
        ]
        proofUses := #[
          { label := label "nat_add_preservation_of_lowering" }
        ]
      },
      {
        key := "informal:nat_add_supported_lowering:statement"
        targetKind := .block
        label := label "nat_add_supported_lowering"
        facet := .statement
        kind := some .lemma
        title := "Supported lowering"
        ownerDisplayName := some "Bob"
        priority := some "P1"
        issueUrl := some "https://example.org/issues/501"
        issueNumber := some 501
      },
      {
        key := "informal:nat_add_canonical_type_recognition:statement"
        targetKind := .block
        label := label "nat_add_canonical_type_recognition"
        facet := .statement
        kind := some .lemma
        title := "Canonical type recognition"
        statementUses := #[{ label := label "nat_add_supported_lowering" }]
      },
      {
        key := "informal:nat_add_cache_collector_empty:statement"
        targetKind := .block
        label := label "nat_add_cache_collector_empty"
        facet := .statement
        kind := some .lemma
        title := "Cache collector empty"
      },
      {
        key := "informal:nat_add_preservation_of_lowering:statement"
        targetKind := .block
        label := label "nat_add_preservation_of_lowering"
        facet := .statement
        kind := some .theorem
        title := "Preservation of lowering"
        parent := some (label "nat_add_group")
        parentTitle := some "Nat.add group"
        codeData := some { externalDecls := #[renderedExternal] }
        usedBy := #[related "nat_add_compiler_preservation" "Nat.add compiler preservation"
          "informal:nat_add_compiler_preservation:statement"]
      },
      {
        key := "informal:nat_add_preservation_of_lowering:proof"
        targetKind := .block
        label := label "nat_add_preservation_of_lowering"
        facet := .proof
        title := "Proof of preservation of lowering"
        parent := some (label "nat_add_group")
        parentTitle := some "Nat.add group"
        proofUses := #[{ label := label "nat_add_supported_lowering" }]
      },
      {
        key := "informal:validated_return:statement"
        targetKind := .block
        label := label "validated_return"
        facet := .statement
        kind := some .theorem
        title := "Validated return"
        proofUses := #[
          { label := label "admission_closure" },
          { label := label "external_spec" },
          { label := label "nat_add_supported_lowering" },
          { label := label "missing_target_node" }
        ]
      },
      {
        key := "informal:admission_closure:statement"
        targetKind := .block
        label := label "admission_closure"
        facet := .statement
        kind := some .theorem
        title := "Admission closure"
        proofUses := #[{ label := label "external_spec" }]
      },
      {
        key := "informal:external_spec:statement"
        targetKind := .block
        label := label "external_spec"
        facet := .statement
        kind := some .theorem
        title := "External spec"
      },
      {
        key := "informal:local_fail_no_blocked_by:statement"
        targetKind := .block
        label := label "local_fail_no_blocked_by"
        facet := .statement
        kind := some .theorem
        title := "Local fail"
      },
      {
        key := "informal:uncaptured_node:statement"
        targetKind := .block
        label := label "uncaptured_node"
        facet := .statement
        kind := some .definition
        title := "Uncaptured node"
      },
      {
        key := "informal:cyc_root:statement"
        targetKind := .block
        label := label "cyc_root"
        facet := .statement
        kind := some .theorem
        title := "Cycle root"
        statementUses := #[{ label := label "cyc_b" }, { label := label "cyc_c" }]
      },
      {
        key := "informal:cyc_b:statement"
        targetKind := .block
        label := label "cyc_b"
        facet := .statement
        kind := some .theorem
        title := "Cycle B"
        statementUses := #[{ label := label "cyc_d" }]
      },
      {
        key := "informal:cyc_c:statement"
        targetKind := .block
        label := label "cyc_c"
        facet := .statement
        kind := some .theorem
        title := "Cycle C"
        statementUses := #[{ label := label "cyc_d" }]
      },
      {
        key := "informal:cyc_d:statement"
        targetKind := .block
        label := label "cyc_d"
        facet := .statement
        kind := some .theorem
        title := "Cycle D"
        statementUses := #[{ label := label "cyc_c" }]
      }
    ]
    groups := #[{
      label := label "nat_add_group"
      title := "Nat.add group"
      declared := true
      entries := #[
        related "nat_add_preservation_of_lowering" "Preservation of lowering"
          "informal:nat_add_preservation_of_lowering:statement",
        related "nat_add_supported_lowering" "Supported lowering"
          "informal:nat_add_supported_lowering:statement",
        related "nat_add_cache_collector_empty" "Cache collector empty"
          "informal:nat_add_cache_collector_empty:statement"
      ]
    }]
  } assessmentFor

/-- info: true -/
#guard_msgs in
#eval show Bool from
  match
    executeQuery frontierRegressionManifest ["work-queue"],
    executeQuery frontierRegressionManifest ["prose-backlog"],
    executeQuery frontierRegressionManifest ["frontier", "nat_add_compiler_preservation"],
    executeQuery frontierRegressionManifest ["frontier", "validated_return"],
    executeQuery frontierRegressionManifest ["frontier", "local_fail_no_blocked_by"],
    executeQuery frontierRegressionManifest ["frontier", "uncaptured_node"],
    executeQuery frontierRegressionManifest ["frontier", "cyc_root"],
    executeQuery frontierRegressionManifest ["node", "nat_add_preservation_of_lowering"],
    executeQuery frontierRegressionManifest ["node-compact", "nat_add_preservation_of_lowering"] with
  | .ok wq, .ok pb, .ok fNat, .ok fVal, .ok fLocal, .ok fUncap, .ok fCyc, .ok nFull, .ok nCompact =>
      -- 1. work-queue stays focused on actionable Lean checks (only external_spec)
      let wqOk :=
        match jsonArrayField? wq "entries" with
        | some entries => entries.size == 1 && jsonArrayHasStringField entries "label" "external_spec"
        | none => false
      -- 2. prose-backlog captures prose-only nodes with owner/priority/links/downstream blockers,
      --    keeps uncaptured nodes out of prose-only entries, and surfaces site-wide unresolved
      --    references separately outside capturedNodeCount/totalCount/entries
      let pbOk :=
        jsonHasApiStability pb &&
        jsonStringField? pb "asOf" == some "partial-capture" &&
        jsonNatField? pb "uncapturedNodeCount" == some 1 &&
        jsonNatField? pb "unresolvedReferenceCount" == some 1 &&
        (jsonArrayField? pb "unresolvedReferences").any (fun refs =>
          refs.size == 1 &&
          (refs[0]?).any (fun r =>
            jsonStringField? r "label" == some "missing_target_node" &&
            jsonStringField? r "referringLabel" == some "validated_return" &&
            jsonStringField? r "reason" == some "missing-target" &&
            jsonStringField? r "capturedSelection" == some "error" &&
            jsonStringField? r "diagnosticCode" == some "missing-target")) &&
        match jsonArrayField? pb "entries" with
        | some entries =>
            !jsonArrayHasStringField entries "label" "uncaptured_node" &&
            !jsonArrayHasStringField entries "label" "external_spec" &&
            !jsonArrayHasStringField entries "label" "missing_target_node" &&
            (entries.find? (fun e => jsonStringField? e "label" == some "nat_add_compiler_preservation")).any (fun e =>
              jsonStringField? e "ownerDisplayName" == some "Alice" &&
              jsonStringField? e "priority" == some "P0" &&
              jsonStringField? e "prUrl" == some "https://example.org/pr/10" &&
              jsonStringField? e "issueUrl" == some "https://example.org/issues/476" &&
              jsonNatField? e "issueNumber" == some 476 &&
              jsonBoolField? e "readyForFormalization" == some false) &&
            (entries.find? (fun e => jsonStringField? e "label" == some "nat_add_supported_lowering")).any (fun e =>
              jsonStringField? e "ownerDisplayName" == some "Bob" &&
              jsonStringField? e "priority" == some "P1" &&
              jsonBoolField? e "readyForFormalization" == some true &&
              (jsonNatField? e "blockingDownstreamCount").any (· >= 2))
        | none => false
      -- 3. frontier nat_add_compiler_preservation surfaces all 3 open prose prerequisites,
      --    distinguishes the checked conditional theorem with compact prose correspondence,
      --    keeps deep-ancestor rows compact (`distance`/`pathLabels`, no verbose `assessment`/`declarations`/`path`),
      --    and recommends formalizing only ready prose prerequisites (not the target itself)
      let fNatOk :=
        jsonHasApiStability fNat &&
        jsonStringField? fNat "asOf" == some "captured-build" &&
        (jsonArrayField? fNat "openProsePrerequisites").any (fun rows =>
          rows.size == 3 &&
          jsonArrayHasStringField rows "label" "nat_add_supported_lowering" &&
          jsonArrayHasStringField rows "label" "nat_add_canonical_type_recognition" &&
          jsonArrayHasStringField rows "label" "nat_add_cache_collector_empty" &&
          (rows.find? (fun r => jsonStringField? r "label" == some "nat_add_canonical_type_recognition")).any (fun r =>
            jsonNatField? r "distance" == some 1 &&
            (jsonArrayField? r "pathLabels").any (fun p =>
              p.size == 2 && jsonArrayContainsString p "nat_add_compiler_preservation" &&
                jsonArrayContainsString p "nat_add_canonical_type_recognition") &&
            (jsonArrayField? r "openPrerequisiteLabels").any (fun ps =>
              ps.size == 1 && jsonArrayContainsString ps "nat_add_supported_lowering") &&
            (jsonField? r "assessment").isNone &&
            (jsonField? r "path").isNone)) &&
        (jsonArrayField? fNat "completeNativeDependencies").any (fun rows =>
          rows.size == 1 &&
          (rows[0]?).any (fun row =>
            jsonStringField? row "label" == some "nat_add_preservation_of_lowering" &&
            jsonNatField? row "distance" == some 1 &&
            (jsonField? row "assessment").isNone &&
            (jsonField? row "declarations").isNone &&
            (jsonField? row "proseCorrespondence" >>= (jsonStringField? · "status")) ==
              some "unassessed" &&
            (jsonField? row "proseCorrespondence" >>= (jsonBoolField? · "hasVerifiedCorrespondence")) ==
              some false)) &&
        (jsonArrayField? fNat "nextActions").any (fun actions =>
          actions.size == 2 &&
          jsonArrayHasStringField actions "label" "nat_add_supported_lowering" &&
          jsonArrayHasStringField actions "label" "nat_add_cache_collector_empty" &&
          !jsonArrayHasStringField actions "label" "nat_add_compiler_preservation")
      -- 4. frontier validated_return distinguishes locally-complete-blocked target & admission_closure
      --    from actionable external_spec and missing_target_node without inventing local proof tasks
      --    and emits compact counts on deep blocked/actionable ancestors
      let fValOk :=
        (jsonField? fVal "target" >>= (jsonField? · "assessment") >>= (jsonStringField? · "state")) ==
          some "locally-complete-blocked" &&
        (jsonField? fVal "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "failedUses")).any (fun uses =>
          uses.any (fun u => jsonStringField? u "code" == some "missing-native-contract" &&
            jsonStringField? u "targetLabel" == some "nat_add_supported_lowering")) &&
        (jsonField? fVal "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "blockedByRequirements")).any
          (fun arr => arr.size == 1) &&
        (jsonArrayField? fVal "actionableNativePrerequisites").any (fun rows =>
          rows.size == 1 &&
          (rows[0]?).any (fun r =>
            jsonStringField? r "label" == some "external_spec" &&
            jsonStringField? r "actionKind" == some "complete-native-proof" &&
            jsonNatField? r "distance" == some 1 &&
            (jsonField? r "localGaps").isNone)) &&
        (jsonArrayField? fVal "blockedNativePrerequisites").any (fun rows =>
          rows.size == 1 &&
          (rows[0]?).any (fun r =>
            jsonStringField? r "label" == some "admission_closure" &&
            jsonBoolField? r "locallyComplete" == some true &&
            jsonNatField? r "distance" == some 1 &&
            (jsonField? r "localGaps").isNone &&
            (jsonField? r "inheritedBlockers").isNone)) &&
        (jsonArrayField? fVal "unresolvedPrerequisites").any (fun rows =>
          rows.size == 1 && jsonArrayHasStringField rows "label" "missing_target_node") &&
        (jsonArrayField? fVal "nextActions").any (fun actions =>
          jsonArrayHasStringField actions "label" "external_spec" &&
          jsonArrayHasStringField actions "label" "missing_target_node" &&
          !jsonArrayHasStringField actions "label" "validated_return" &&
          !jsonArrayHasStringField actions "label" "admission_closure")
      -- 5. F5 case: locally failing requirement with empty blockedBy is surfaced in localGaps
      let fLocalOk :=
        (jsonField? fLocal "target" >>= (jsonField? · "localGaps") >>= (jsonArrayField? · "failingRequirements")).any
          (fun arr => arr.size == 1) &&
        (jsonField? fLocal "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "blockedByRequirements")).any
          (fun arr => arr.isEmpty)
      -- 6. uncaptured node stays uncaptured with no fabricated actions
      let fUncapOk :=
        jsonStringField? fUncap "asOf" == some "uncaptured" &&
        (jsonField? fUncap "target" >>= (jsonField? · "assessment") >>= (jsonStringField? · "state")) == some "uncaptured" &&
        (jsonArrayField? fUncap "nextActions").any (·.isEmpty)
      -- 7. diamond cycle (cyc_c <-> cyc_d reached via cyc_b/cyc_c) yields a rooted closed cycle path
      let fCycOk :=
        (jsonArrayField? fCyc "cycles").any (fun cs =>
          cs.any fun c =>
            match jsonArrayField? c "path", jsonStringField? c "to" with
            | some steps, some cycleTarget =>
                steps.size >= 3 &&
                (steps[0]?).any (fun s => jsonStringField? s "from" == some "cyc_root") &&
                (steps.back?).any (fun s => jsonStringField? s "to" == some cycleTarget) &&
                (steps.pop).any (fun s => jsonStringField? s "to" == some cycleTarget)
            | _, _ => false)
      -- 8. node-compact preserves declarations/provenance/status while omitting render HTML & group siblings
      let compactOk :=
        jsonHasApiStability nCompact &&
        jsonStringField? nCompact "label" == some "nat_add_preservation_of_lowering" &&
        jsonStringField? nCompact "parentTitle" == some "Nat.add group" &&
        (jsonField? nCompact "group").isNone &&
        (jsonField? nCompact "codeData").isNone &&
        (jsonField? nCompact "proof").isNone &&
        (jsonArrayField? nCompact "usedByLabels").any (fun arr =>
          jsonArrayContainsString arr "nat_add_compiler_preservation") &&
        (jsonArrayField? nCompact "declarations").any (fun decls =>
          decls.size == 1 &&
          (decls[0]?).any (fun d =>
            jsonStringField? d "name" == some "FIR.NatAdd.preservation" &&
            jsonStringField? d "moduleName" == some "FIR.NatAdd" &&
            jsonStringField? d "sourcePath" == some "FIR/NatAdd.lean" &&
            (jsonField? d "render").isNone)) &&
        (jsonField? nCompact "status" >>= (jsonField? · "proseCorrespondence") >>= (jsonStringField? · "status")) ==
          some "unassessed" &&
        nCompact.compress.length < nFull.compress.length
      wqOk && pbOk && fNatOk && fValOk && fLocalOk && fUncapOk && fCycOk && compactOk
  | _, _, _, _, _, _, _, _, _ => false

-- Regression tests for Astra review findings:
-- (1) Lean-to-Lean `proves` cannot fabricate prose correspondence, and unrelated
--     unfinished foreign/proves relations cannot suppress verified prose correspondence;
-- (2) unavailable proof bodies emit `resolve-verification-gap` and incomplete
--     computational definitions emit `complete-native-implementation`;
-- (3) selected uses are judged by their exact selected requirement keys;
-- (4) punctuated Lean names serialized with guillemets (`«lemma.one»`) resolve cleanly;
-- (5) `node-compact` merges reverse authored uses when `usedBy` is empty.
private def astraEdgeCaseManifest : ManifestFile :=
  let leanKey (node : String) : Json :=
    Json.mkObj [("node", Json.str node), ("origin", Json.str "blueprintFixtures"), ("format", Json.str "lean"), ("role", Json.str "proof")]
  let versoKey (node : String) : Json :=
    Json.mkObj [("node", Json.str node), ("origin", Json.str "blueprintFixtures"), ("format", Json.str "verso"), ("role", Json.str "statement")]
  let rocqKey (node : String) : Json :=
    Json.mkObj [("node", Json.str node), ("origin", Json.str "blueprintFixtures"), ("format", Json.str "rocq"), ("role", Json.str "proof")]
  let leanOnlyProvesDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "lean_only_proves" `proof "complete" true]),
      ("translations", Json.arr #[
        Json.mkObj [
          ("value", Json.mkObj [
            ("key", Json.mkObj [("project", Json.str "P"), ("name", Json.str "lean_proves")]),
            ("kind", Json.str "proves"),
            ("source", Json.arr #[Json.mkObj [("realization", leanKey "lean_only_proves")]]),
            ("target", Json.arr #[Json.mkObj [("realization", leanKey "lean_only_proves")]])]),
          ("result", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true), ("blockedBy", Json.arr #[])])]
      ]),
      ("requirements", Json.arr #[])]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let verifiedProseWithForeignDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[
        fixtureRealizationJson ⟨label "verified_prose_node", `blueprintFixtures, `verso, `statement⟩ (.prose `P)
          "unassessed" false #[reportedDocumentJson `verso],
        ordinaryFixtureModel "verified_prose_node" `proof "complete" true,
        fixtureRealizationJson ⟨label "verified_prose_node", `blueprintFixtures, `rocq, `proof⟩ (.forSystem `rocq `P) "blocked" false
      ]),
      ("translations", Json.arr #[
        Json.mkObj [
          ("value", Json.mkObj [
            ("key", Json.mkObj [("project", Json.str "P"), ("name", Json.str "verso_to_lean")]),
            ("kind", Json.str "correspondence"),
            ("source", Json.arr #[Json.mkObj [("realization", versoKey "verified_prose_node")]]),
            ("target", Json.arr #[Json.mkObj [("realization", leanKey "verified_prose_node")]])]),
          ("result", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true), ("blockedBy", Json.arr #[])])],
        Json.mkObj [
          ("value", Json.mkObj [
            ("key", Json.mkObj [("project", Json.str "P"), ("name", Json.str "rocq_to_lean")]),
            ("kind", Json.str "correspondence"),
            ("source", Json.arr #[Json.mkObj [("realization", rocqKey "verified_prose_node")]]),
            ("target", Json.arr #[Json.mkObj [("realization", leanKey "verified_prose_node")]])]),
          ("result", Json.mkObj [("status", Json.str "blocked"), ("localComplete", Json.bool false), ("blockedBy", Json.arr #[])])]
      ]),
      ("requirements", Json.arr #[])]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let unavailableBodyDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "hidden_body_node" `proof]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[
        Json.mkObj [
          ("value", toJson (ordinaryFixtureRequirement "hidden_body_node" `proof)),
          ("localResult", Json.mkObj [
            ("status", Json.str "blocked"),
            ("localComplete", Json.bool false),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[Json.mkObj [("code", Json.str "validation-unavailable")]])]),
          ("result", Json.mkObj [
            ("status", Json.str "blocked"),
            ("localComplete", Json.bool false),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[Json.mkObj [("code", Json.str "validation-unavailable")]])])]
      ])]),
    ("nativeLocalSummary", Json.mkObj [
      ("ordinaryNativeRequirements", Json.arr #[toJson (ordinaryFixtureRequirement "hidden_body_node" `proof).key])
    ]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let implPendingDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "comp_impl_node" `implementation]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[
        Json.mkObj [
          ("value", toJson (ordinaryFixtureRequirement "comp_impl_node" `implementation)),
          ("localResult", Json.mkObj [
            ("status", Json.str "pending"),
            ("localComplete", Json.bool false),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[])]),
          ("result", Json.mkObj [
            ("status", Json.str "pending"),
            ("localComplete", Json.bool false),
            ("blockedBy", Json.arr #[]),
            ("diagnostics", Json.arr #[])])]
      ])]),
    ("nativeLocalSummary", Json.mkObj [
      ("ordinaryNativeRequirements", Json.arr #[toJson (ordinaryFixtureRequirement "comp_impl_node" `implementation).key])
    ]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let lemmaOneStmt := ordinaryFixtureRequirement "lemma.one" `statement
  let lemmaOneProof := ordinaryFixtureRequirement "lemma.one" `proof
  let lemmaOneStmtReqKey := toJson lemmaOneStmt.key
  let lemmaOneProofReqKey := toJson lemmaOneProof.key
  let lemmaOneDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[
        ordinaryFixtureModel "lemma.one" `statement "complete" true,
        ordinaryFixtureModel "lemma.one" `proof "pending" false]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[
        Json.mkObj [
          ("value", toJson lemmaOneStmt),
          ("localResult", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])]),
          ("result", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])])],
        Json.mkObj [
          ("value", toJson lemmaOneProof),
          ("localResult", Json.mkObj [("status", Json.str "pending"), ("localComplete", Json.bool false), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])]),
          ("result", Json.mkObj [("status", Json.str "pending"), ("localComplete", Json.bool false), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])])]
      ])]),
    ("nativeLocalSummary", Json.mkObj [
      ("ordinaryNativeRequirements", Json.arr #[lemmaOneStmtReqKey, lemmaOneProofReqKey])
    ]),
    ("uses", Json.arr #[]),
    ("sourceDiagnostics", Json.arr #[])]
  let stmtConsumerDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "stmt_consumer" `statement]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[])]),
    ("uses", Json.arr #[
      Json.mkObj [
        ("source", toJson (label "stmt_consumer")),
        ("sourceOrigin", toJson `blueprintFixtures),
        ("sourceContext", toJson ordinaryFixtureContext),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", Json.str "statement"),
        -- Serialized Lean Name with punctuation (`Name.mkSimple "lemma.one"` -> `"«lemma.one»"`).
        ("reference", Json.mkObj [("label", toJson (label "lemma.one")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool true),
        ("selectionComplete", Json.bool true),
        ("unfinishedRequirements", Json.arr #[]),
        ("selection", Json.mkObj [("ok", Json.arr #[lemmaOneStmtReqKey])])]
    ]),
    ("sourceDiagnostics", Json.arr #[])]
  let proofConsumerDetails : Json := Json.mkObj [
    ("assessment", Json.mkObj [
      ("realizations", Json.arr #[ordinaryFixtureModel "proof_consumer" `proof]),
      ("translations", Json.arr #[]),
      ("requirements", Json.arr #[])]),
    ("uses", Json.arr #[
      Json.mkObj [
        ("source", toJson (label "proof_consumer")),
        ("sourceOrigin", toJson `blueprintFixtures),
        ("sourceContext", toJson ordinaryFixtureContext),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", Json.str "proof"),
        ("reference", Json.mkObj [("label", toJson (label "lemma.one")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool true),
        ("selectionComplete", Json.bool false),
        ("unfinishedRequirements", Json.arr #[lemmaOneProofReqKey]),
        ("selection", Json.mkObj [("ok", Json.arr #[lemmaOneProofReqKey])])]
    ]),
    ("sourceDiagnostics", Json.arr #[])]
  let assessmentFor (name : Name) : Option Informal.Realizations.NodeAssessment :=
    if name == label "lean_only_proves" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := true,
        proofRoleComplete := some true, requiredComplete := true,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := leanOnlyProvesDetails
      }
    else if name == label "verified_prose_node" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := true,
        proofRoleComplete := some true, requiredComplete := true,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := verifiedProseWithForeignDetails
      }
    else if name == label "hidden_body_node" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := some false, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := unavailableBodyDetails
      }
    else if name == label "comp_impl_node" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := false,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := implPendingDetails
      }
    else if name == label "lemma.one" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := some false, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := lemmaOneDetails
      }
    else if name == label "stmt_consumer" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := true,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := stmtConsumerDetails
      }
    else if name == label "proof_consumer" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := true,
        proofRoleComplete := some true, requiredComplete := false,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := true, proofDependenciesComplete := false,
        details := proofConsumerDetails
      }
    else
      none
  withNodeRows {
    previews := #[
      { key := "informal:lean_only_proves:statement", targetKind := .block, label := label "lean_only_proves",
        facet := .statement, kind := some .theorem, title := "Lean-only proves" },
      { key := "informal:verified_prose_node:statement", targetKind := .block, label := label "verified_prose_node",
        facet := .statement, kind := some .theorem, title := "Verified prose with foreign" },
      { key := "informal:hidden_body_node:statement", targetKind := .block, label := label "hidden_body_node",
        facet := .statement, kind := some .theorem, title := "Hidden body theorem" },
      { key := "informal:comp_impl_node:statement", targetKind := .block, label := label "comp_impl_node",
        facet := .statement, kind := some .definition, title := "Computational implementation" },
      { key := "informal:lemma.one:statement", targetKind := .block, label := label "lemma.one",
        authoredLabel := "lemma.one", facet := .statement, kind := some .lemma, title := "Lemma one" },
      { key := "informal:stmt_consumer:statement", targetKind := .block, label := label "stmt_consumer",
        facet := .statement, kind := some .definition, title := "Statement consumer",
        statementUses := #[{ label := label "lemma.one" }] },
      { key := "informal:proof_consumer:statement", targetKind := .block, label := label "proof_consumer",
        facet := .statement, kind := some .theorem, title := "Proof consumer",
        proofUses := #[{ label := label "lemma.one" }] }
    ]
  } assessmentFor

/-- info: true -/
#guard_msgs in
#eval show Bool from
  match
    executeQuery astraEdgeCaseManifest ["node-compact", "lean_only_proves"],
    executeQuery astraEdgeCaseManifest ["node-compact", "verified_prose_node"],
    executeQuery astraEdgeCaseManifest ["frontier", "hidden_body_node"],
    executeQuery astraEdgeCaseManifest ["frontier", "comp_impl_node"],
    executeQuery astraEdgeCaseManifest ["frontier", "stmt_consumer"],
    executeQuery astraEdgeCaseManifest ["frontier", "proof_consumer"],
    executeQuery astraEdgeCaseManifest ["node-compact", "lemma.one"] with
  | .ok cLean, .ok cProse, .ok fHidden, .ok fImpl, .ok fStmt, .ok fProof, .ok cLemma =>
      -- P1a: Lean-to-Lean `proves` does not fabricate verified prose correspondence
      let p1aOk :=
        (jsonField? cLean "status" >>= (jsonField? · "proseCorrespondence")).any fun pc =>
          jsonStringField? pc "status" == some "none" &&
          jsonBoolField? pc "hasVerifiedCorrespondence" == some false &&
          (jsonArrayField? pc "translations").any (·.isEmpty) &&
          (jsonArrayField? pc "otherTranslations").any (·.size == 1)
      -- P1b: Unfinished Rocq-to-Lean relation does not suppress verified Verso-to-Lean correspondence
      let p1bOk :=
        (jsonField? cProse "status" >>= (jsonField? · "proseCorrespondence")).any fun pc =>
          jsonStringField? pc "status" == some "complete" &&
          jsonBoolField? pc "hasVerifiedCorrespondence" == some true &&
          (jsonArrayField? pc "translations").any (·.size == 1) &&
          (jsonArrayField? pc "otherTranslations").any (·.size == 1) &&
          (jsonArrayField? pc "otherRealizations").any (·.size == 1)
      -- P2-2a: Unavailable proof body emits `resolve-verification-gap`, not `complete-native-proof`
      let p2HiddenOk :=
        (jsonArrayField? fHidden "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-verification-gap")
      -- P2-2b: Incomplete computational implementation emits `complete-native-implementation`
      let p2ImplOk :=
        (jsonArrayField? fImpl "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any (fun a => jsonStringField? a "kind" == some "complete-native-implementation")
      -- P2-3 & P2-4: Statement use of `«lemma.one»` whose statement is complete (proof pending)
      -- is NOT reported as an unfinished selected use or missing target
      let p2StmtOk :=
        (jsonField? fStmt "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "unfinishedSelectedUses")).any
          (·.isEmpty)
      -- P2-3 & P2-4 counterpart: Proof use of `«lemma.one»` IS reported with unquoted label `"lemma.one"`
      -- and state `"native-actionable"` (not `"missing-target"`)
      let p2ProofOk :=
        (jsonField? fProof "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "unfinishedSelectedUses")).any fun uses =>
          uses.size == 1 &&
          (uses[0]?).any fun u =>
            jsonStringField? u "targetLabel" == some "lemma.one" &&
            jsonStringField? u "axis" == some "proof" && (jsonField? u "role").isNone &&
            jsonStringField? u "targetState" == some "native-actionable" &&
            (jsonArrayField? u "unfinishedRequirementKeys").any (·.size == 1)
      -- P2-5: `node-compact` merges reverse authored uses even when `usedBy` is empty
      let p2ReverseOk :=
        (jsonArrayField? cLemma "usedByLabels").any fun arr =>
          jsonArrayContainsString arr "stmt_consumer" &&
          jsonArrayContainsString arr "proof_consumer"
      p1aOk && p1bOk && p2HiddenOk && p2ImplOk && p2StmtOk && p2ProofOk && p2ReverseOk
  | _, _, _, _, _, _, _ => false

-- Regression tests for Astra round-2 review findings using real `ToJson` shapes
-- from `Informal.Realizations`, `Informal.Validation`, and `Informal.Translations`:
-- (1) Verso-to-Rocq correspondence alone does not mark prose correspondence verified,
--     and pending Verso-to-Rocq does not suppress verified Verso-to-Lean correspondence;
-- (2) unavailable native proof body + unrelated pending review/foreign check still
--     emits `resolve-verification-gap` (real `Expectation.check` / `Subject.declaration` JSON);
-- (3) failed foreign-only uses do not appear in `inheritedBlockers` (both when
--     `selectedLeanUseCount == 0` and when mixed with a selected native Lean use);
-- (4) cross-node prose-to-Lean correspondence resolves endpoint languages across
--     all manifest nodes.
private def astraRound2Manifest : ManifestFile :=
  let leanCtx (proj : Name) : Informal.Realizations.Context := { system := some `lean, project := proj }
  let versoCtx (proj : Name) : Informal.Realizations.Context := { system := none, project := proj }
  let rocqCtx (proj : Name) : Informal.Realizations.Context := { system := some `rocq, project := proj }
  let mkReal (node name : Name) (ctx : Informal.Realizations.Context) (role : Name)
      (status : String) (localComplete : Bool) : Json :=
    let model : Informal.Realizations.Realization := {
      key := ⟨node, if name == `lean || name == `verso || name == `rocq then `blueprintFixtures else name,
        ctx.system.getD `verso, role⟩, context := ctx
    }
    Json.mkObj [
      ("value", toJson model),
      ("result", Json.mkObj [("status", Json.str status), ("localComplete", Json.bool localComplete)]),
      ("declarations", Json.arr #[]),
      ("ordinaryNative", Json.bool (ctx.system == some `lean)),
      ("documents", Json.arr (if ctx.system.isNone then #[reportedDocumentJson `verso] else #[]))
    ]
  let mkTrans (proj name : Name) (kind : Informal.Translations.TranslationKind)
      (src tgt : Informal.Realizations.RealizationKey)
      (status : String) (localComplete : Bool) : Json :=
    let trans : Informal.Translations.Translation := {
      key := ⟨proj, name⟩, kind := kind, source := #[src], target := #[tgt]
    }
    Json.mkObj [
      ("value", toJson trans),
      ("result", Json.mkObj [
        ("status", Json.str status),
        ("localComplete", Json.bool localComplete),
        ("blockedBy", Json.arr #[])
      ])
    ]
  let mkReq (req : Informal.Validation.Requirement) (localStatus finalStatus : String) : Json :=
    Json.mkObj [
      ("value", toJson req),
      ("localResult", Json.mkObj [
        ("status", Json.str localStatus),
        ("localComplete", Json.bool (localStatus == "complete")),
        ("blockedBy", Json.arr #[]),
        ("diagnostics", Json.arr #[])
      ]),
      ("result", Json.mkObj [
        ("status", Json.str finalStatus),
        ("localComplete", Json.bool (finalStatus == "complete")),
        ("blockedBy", Json.arr #[]),
        ("diagnostics", Json.arr #[])
      ])
    ]
  let mkDetails (reals trans reqs uses : Array Json) (ordinaryNativeReqs : Array Json := #[]) : Json :=
    Json.mkObj [
      ("assessment", Json.mkObj [
        ("realizations", Json.arr reals),
        ("translations", Json.arr trans),
        ("requirements", Json.arr reqs)
      ]),
      ("nativeLocalSummary", Json.mkObj [
        ("ordinaryNativeRequirements", Json.arr ordinaryNativeReqs)
      ]),
      ("uses", Json.arr uses),
      ("sourceDiagnostics", Json.arr #[])
    ]
  let versoRocqOnlyDetails := mkDetails
    #[
      mkReal (label "verso_rocq_only") `verso (versoCtx `P) `statement "unassessed" false,
      mkReal (label "verso_rocq_only") `rocq (rocqCtx `P) `proof "complete" true
    ]
    #[
      mkTrans `P `verso_to_rocq .correspondence ⟨label "verso_rocq_only", `blueprintFixtures, `verso, `statement⟩ ⟨label "verso_rocq_only", `blueprintFixtures, `rocq, `proof⟩ "complete" true
    ]
    #[] #[]
  let versoLeanPlusRocqPendingDetails := mkDetails
    #[
      mkReal (label "verso_lean_rocq_mixed") `verso (versoCtx `P) `statement "unassessed" false,
      mkReal (label "verso_lean_rocq_mixed") `lean (leanCtx `P) `proof "complete" true,
      mkReal (label "verso_lean_rocq_mixed") `rocq (rocqCtx `P) `proof "pending" false
    ]
    #[
      mkTrans `P `verso_to_lean .correspondence ⟨label "verso_lean_rocq_mixed", `blueprintFixtures, `verso, `statement⟩ ⟨label "verso_lean_rocq_mixed", `blueprintFixtures, `lean, `proof⟩ "complete" true,
      mkTrans `P `verso_to_rocq .correspondence ⟨label "verso_lean_rocq_mixed", `blueprintFixtures, `verso, `statement⟩ ⟨label "verso_lean_rocq_mixed", `blueprintFixtures, `rocq, `proof⟩ "pending" false
    ]
    #[] #[]
  let hiddenBodyRealKey : Informal.Realizations.RealizationKey := ⟨label "hidden_body_with_review", `proof_real, `lean, `proof⟩
  let hiddenBodyObj : Informal.Realizations.ObjectKey := ⟨leanCtx `P, "Pkg.hiddenBody"⟩
  let hiddenBodyRocqKey : Informal.Realizations.RealizationKey := ⟨label "hidden_body_with_review", `rocq_real, `rocq, `proof⟩
  let hiddenBodyRocqObj : Informal.Realizations.ObjectKey := ⟨rocqCtx `P, "Rocq.hiddenBody"⟩
  let hiddenBodyProofReqKey : Informal.Realizations.RequirementKey :=
    ⟨.declaration hiddenBodyRealKey hiddenBodyObj, `proof⟩
  let hiddenBodyWithReviewDetails := mkDetails
    #[
      mkReal (label "hidden_body_with_review") `proof_real (leanCtx `P) `proof "blocked" false,
      mkReal (label "hidden_body_with_review") `rocq_real (rocqCtx `P) `proof "pending" false
    ]
    #[]
    #[
      mkReq {
        key := hiddenBodyProofReqKey
        expected := .check Informal.Validation.NativeLean.bodyValidator
        coverage := .dependencyClosure
      } "blocked" "blocked",
      mkReq {
        key := ⟨.realization hiddenBodyRocqKey, `review⟩
        expected := .review `mathematicalProof `reviewer
      } "pending" "pending",
      mkReq {
        key := ⟨.declaration hiddenBodyRocqKey hiddenBodyRocqObj, `proof⟩
        expected := .check `rocq.proof
      } "pending" "pending"
    ]
    #[]
    #[toJson hiddenBodyProofReqKey]
  let foreignOnlyUseErr : Json := Json.mkObj [
    ("source", toJson (label "foreign_use_zero_selected")),
    ("sourceOrigin", toJson `lean_stmt),
    ("sourceContext", toJson (some (leanCtx `ForeignProj))),
    ("owner", toJson (Informal.Realizations.UseOwner.realization `rocq_real `rocq none)),
    ("axis", toJson `proof),
    ("reference", Json.mkObj [("label", toJson (label "helper_dep")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
    ("defaultVisible", Json.bool true),
    ("selectedByOrdinaryNative", Json.bool false),
    ("selection", Json.mkObj [("error", Json.mkObj [
      ("code", Json.str "missing-native-contract"),
      ("subject", Json.str "helper_dep"),
      ("message", Json.str "foreign-only failed use")
    ])])
  ]
  let foreignUseZeroDetails := mkDetails
    #[mkReal (label "foreign_use_zero_selected") `lean_stmt (leanCtx `MainProj) `statement "complete" true]
    #[] #[] #[foreignOnlyUseErr]
  let helperStmtReq : Informal.Validation.Requirement := {
    key := ⟨.declaration ⟨label "helper_dep", `lean_stmt, `lean, `statement⟩ ⟨leanCtx `MainProj, "Pkg.helperDep"⟩, `statement⟩
    expected := .check Informal.Validation.NativeLean.statementValidator
    coverage := .dependencyClosure
  }
  let helperDepDetails := mkDetails
    #[mkReal (label "helper_dep") `lean_stmt (leanCtx `MainProj) `statement "complete" true]
    #[]
    #[mkReq helperStmtReq "complete" "complete"]
    #[]
    #[toJson helperStmtReq.key]

  let invalidUse := [
    ("source", toJson (label "mixed_native_and_foreign_uses")),
    ("sourceOrigin", toJson `lean_stmt),
    ("sourceContext", toJson (leanCtx `MainProj)),
    ("owner", toJson Informal.Realizations.UseOwner.concept),
    ("axis", toJson `statement),
    ("defaultVisible", Json.bool true),
    ("selectedByOrdinaryNative", Json.bool true),
    ("reference", Json.mkObj [("label", toJson (label "helper_dep")),
      ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
    ("selection", Json.mkObj [("error", Json.mkObj [("code", Json.str "missing-target")])])]
  let invalidUses : Array Json := #[
    Json.mkObj (invalidUse.filter (·.1 != "owner")),
    (Json.mkObj invalidUse).setObjVal! "owner" (Json.str "malformed-owner"),
    Json.mkObj (invalidUse.filter (·.1 != "sourceContext"))]
  let mixedUsesDetails := mkDetails
    #[mkReal (label "mixed_native_and_foreign_uses") `lean_stmt (leanCtx `MainProj) `statement "complete" true]
    #[] #[]
    (#[
      -- Selected native Lean use (complete)
      Json.mkObj [
        ("source", toJson (label "mixed_native_and_foreign_uses")),
        ("sourceOrigin", toJson `lean_stmt),
        ("sourceContext", toJson (some (leanCtx `MainProj))),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", toJson `statement),
        ("reference", Json.mkObj [("label", toJson (label "helper_dep")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool true),
        ("selectionComplete", Json.bool true),
        ("unfinishedRequirements", Json.arr #[]),
        ("selection", Json.mkObj [("ok", Json.arr #[toJson helperStmtReq.key])])
      ],
      -- Foreign-project failed use (must be excluded)
      Json.mkObj [
        ("source", toJson (label "mixed_native_and_foreign_uses")),
        ("sourceOrigin", toJson `lean_stmt),
        ("sourceContext", toJson (some (leanCtx `ForeignProj))),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", toJson `statement),
        ("reference", Json.mkObj [("label", toJson (label "helper_dep")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool false),
        ("selection", Json.mkObj [("error", Json.mkObj [
          ("code", Json.str "missing-native-contract"),
          ("subject", Json.str "helper_dep"),
          ("message", Json.str "wrong project")
        ])])
      ],
      -- Non-matching role failed use (node only owns `statement`, not `proof`)
      Json.mkObj [
        ("source", toJson (label "mixed_native_and_foreign_uses")),
        ("sourceOrigin", toJson `lean_stmt),
        ("sourceContext", toJson (some (leanCtx `MainProj))),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", toJson `proof),
        ("reference", Json.mkObj [("label", toJson (label "helper_dep")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool false),
        ("selection", Json.mkObj [("error", Json.mkObj [
          ("code", Json.str "missing-use-owner"),
          ("subject", Json.str "mixed_native_and_foreign_uses"),
          ("message", Json.str "no proof owner")
        ])])
      ],
      -- Null sourceContext failed use (must be excluded)
      Json.mkObj [
        ("source", toJson (label "mixed_native_and_foreign_uses")),
        ("sourceOrigin", toJson `lean_stmt),
        ("sourceContext", Json.null),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", toJson `proof),
        ("reference", Json.mkObj [("label", toJson (label "helper_dep")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool false),
        ("selection", Json.mkObj [("error", Json.mkObj [
          ("code", Json.str "missing-use-owner"),
          ("subject", Json.str "mixed_native_and_foreign_uses"),
          ("message", Json.str "null context")
        ])])
      ]
    ] ++ invalidUses)
  let crossNodeTrans := mkTrans `P `cross_prose_to_lean .correspondence
    ⟨label "cross_node_prose", `prose, `verso, `statement⟩ ⟨label "cross_node_lean", `blueprintFixtures, `lean, `proof⟩ "complete" true
  let crossNodeProseDetails := mkDetails
    #[mkReal (label "cross_node_prose") `prose (versoCtx `P) `statement "unassessed" false]
    #[crossNodeTrans] #[] #[]
  let crossNodeLeanDetails := mkDetails
    #[mkReal (label "cross_node_lean") `lean (leanCtx `P) `proof "complete" true]
    #[crossNodeTrans] #[] #[]
  let assessmentFor (name : Name) : Option Informal.Realizations.NodeAssessment :=
    if name == label "verso_rocq_only" then
      some {
        hasNativeDeclarations := false, nativeStatementComplete := false,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := versoRocqOnlyDetails
      }
    else if name == label "verso_lean_rocq_mixed" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := true,
        proofRoleComplete := some true, requiredComplete := true,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := versoLeanPlusRocqPendingDetails
      }
    else if name == label "hidden_body_with_review" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := some false, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := hiddenBodyWithReviewDetails
      }
    else if name == label "foreign_use_zero_selected" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := true,
        selectedLeanUseCount := 0,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := foreignUseZeroDetails
      }
    else if name == label "helper_dep" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := true,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := helperDepDetails
      }
    else if name == label "mixed_native_and_foreign_uses" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := true,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := mixedUsesDetails
      }
    else if name == label "cross_node_prose" then
      some {
        hasNativeDeclarations := false, nativeStatementComplete := false,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := crossNodeProseDetails
      }
    else if name == label "cross_node_lean" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := true,
        proofRoleComplete := some true, requiredComplete := true,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := crossNodeLeanDetails
      }
    else
      none
  withNodeRows {
    previews := #[
      { key := "informal:verso_rocq_only:statement", targetKind := .block, label := label "verso_rocq_only",
        facet := .statement, kind := some .theorem, title := "Verso to Rocq only" },
      { key := "informal:verso_lean_rocq_mixed:statement", targetKind := .block, label := label "verso_lean_rocq_mixed",
        facet := .statement, kind := some .theorem, title := "Verso to Lean plus Rocq" },
      { key := "informal:hidden_body_with_review:statement", targetKind := .block, label := label "hidden_body_with_review",
        facet := .statement, kind := some .theorem, title := "Hidden body with review" },
      { key := "informal:foreign_use_zero_selected:statement", targetKind := .block, label := label "foreign_use_zero_selected",
        facet := .statement, kind := some .definition, title := "Foreign use with zero selected" },
      { key := "informal:helper_dep:statement", targetKind := .block, label := label "helper_dep",
        facet := .statement, kind := some .definition, title := "Helper dep" },
      { key := "informal:mixed_native_and_foreign_uses:statement", targetKind := .block, label := label "mixed_native_and_foreign_uses",
        facet := .statement, kind := some .definition, title := "Mixed native and foreign uses",
        statementUses := #[{ label := label "helper_dep" }] },
      { key := "informal:cross_node_prose:statement", targetKind := .block, label := label "cross_node_prose",
        facet := .statement, kind := some .theorem, title := "Cross-node prose" },
      { key := "informal:cross_node_lean:statement", targetKind := .block, label := label "cross_node_lean",
        facet := .statement, kind := some .theorem, title := "Cross-node Lean" }
    ]
  } assessmentFor

/-- info: true -/
#guard_msgs in
#eval show Bool from
  match
    executeQuery astraRound2Manifest ["node-compact", "verso_rocq_only"],
    executeQuery astraRound2Manifest ["node-compact", "verso_lean_rocq_mixed"],
    executeQuery astraRound2Manifest ["frontier", "hidden_body_with_review"],
    executeQuery astraRound2Manifest ["frontier", "foreign_use_zero_selected"],
    executeQuery astraRound2Manifest ["frontier", "mixed_native_and_foreign_uses"],
    executeQuery astraRound2Manifest ["node-compact", "cross_node_lean"],
    executeQuery astraRound2Manifest ["node-compact", "cross_node_prose"] with
  | .ok cRocqOnly, .ok cMixedProse, .ok fHiddenRev, .ok fZeroSel, .ok fMixedUses, .ok cCrossLean, .ok cCrossProse =>
      -- R2-1a: Verso-to-Rocq correspondence alone stays in `otherTranslations` with `hasVerifiedCorrespondence: false`
      let r1aOk :=
        (jsonField? cRocqOnly "status" >>= (jsonField? · "proseCorrespondence")).any fun pc =>
          jsonStringField? pc "status" == some "unassessed" &&
          jsonBoolField? pc "hasVerifiedCorrespondence" == some false &&
          (jsonArrayField? pc "translations").any (·.isEmpty) &&
          (jsonArrayField? pc "otherTranslations").any (·.size == 1)
      -- R2-1b: Pending Verso-to-Rocq does not suppress verified Verso-to-Lean correspondence
      let r1bOk :=
        (jsonField? cMixedProse "status" >>= (jsonField? · "proseCorrespondence")).any fun pc =>
          jsonStringField? pc "status" == some "complete" &&
          jsonBoolField? pc "hasVerifiedCorrespondence" == some true &&
          (jsonArrayField? pc "translations").any (·.size == 1) &&
          (jsonArrayField? pc "otherTranslations").any (·.size == 1)
      -- R2-2: Real `ToJson` native check (blocked) + unrelated pending review/rocq check emits `resolve-verification-gap`
      let r2Ok :=
        (jsonField? fHiddenRev "target" >>= (jsonField? · "localGaps") >>= (jsonArrayField? · "failingRequirements")).any (fun reqs =>
          reqs.size == 3 &&
          (reqs.filter (fun r => jsonBoolField? r "isNativeLean" == some true)).size == 1) &&
        (jsonArrayField? fHiddenRev "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-verification-gap")
      -- R2-3a: Complete node with `selectedLeanUseCount == 0` ignores failed foreign-only uses
      let r3aOk :=
        (jsonField? fZeroSel "target" >>= (jsonField? · "inheritedBlockers")).any fun inh =>
          (jsonArrayField? inh "failedUses").any (·.isEmpty) &&
          (jsonArrayField? inh "unfinishedSelectedUses").any (·.isEmpty)
      -- R2-3b: Mixed node with 1 complete native use ignores foreign-project, mismatched-role, and null-context failed uses
      let r3bOk :=
        (jsonField? fMixedUses "target" >>= (jsonField? · "inheritedBlockers")).any fun inh =>
          (jsonArrayField? inh "failedUses").any (·.isEmpty) &&
          (jsonArrayField? inh "unfinishedSelectedUses").any (·.isEmpty)
      -- R2-4: Cross-node prose-to-Lean correspondence resolves endpoint languages across manifest nodes
      let r4Ok :=
        (jsonField? cCrossLean "status" >>= (jsonField? · "proseCorrespondence")).any (fun pc =>
          jsonStringField? pc "status" == some "complete" &&
          jsonBoolField? pc "hasVerifiedCorrespondence" == some true &&
          (jsonArrayField? pc "translations").any (·.size == 1) &&
          (jsonArrayField? pc "otherTranslations").any (·.isEmpty)) &&
        (jsonField? cCrossProse "status" >>= (jsonField? · "proseCorrespondence")).any (fun pc =>
          jsonStringField? pc "status" == some "complete" &&
          jsonBoolField? pc "hasVerifiedCorrespondence" == some true &&
          (jsonArrayField? pc "translations").any (·.size == 1) &&
          (jsonArrayField? pc "otherTranslations").any (·.isEmpty))
      r1aOk && r1bOk && r2Ok && r3aOk && r3bOk && r4Ok
  | _, _, _, _, _, _, _ => false

-- Regression tests for Production Astra round-3 findings (verified against live Manual capture):
-- (1) `def auditNat : Nat := by sorry` has `nativeStatementComplete := false` and graph stage
--     `statement`, with sole failing native contract `implementation` -> must keep `nextStep = "statement"`
--     while emitting `complete-native-implementation`;
-- (2) `theorem auditVia : True := auditGap` has `knownSorry` with `origin = dependency` only ->
--     must emit `resolve-dependency-sorry`, while direct `auditGap` retains `complete-native-proof`;
-- (3) off-site registered dependency (complete) vs off-site incomplete vs genuinely missing target:
--     complete off-site stays visible as `off-site-complete` with empty `unfinishedSelectedUses` and
--     no `resolve-missing-target`; incomplete off-site reports `off-site-incomplete` with exact keys
--     and no `resolve-missing-target`; only `selection.error.code = "missing-target"` emits
--     `resolve-missing-target`.
private def astraRound3Manifest : ManifestFile :=
  let leanCtx (proj : Name) : Informal.Realizations.Context := { system := some `lean, project := proj }
  let mkReal (node name : Name) (ctx : Informal.Realizations.Context) (role : Name)
      (status : String) (localComplete : Bool) : Json :=
    let model : Informal.Realizations.Realization := {
      key := ⟨node, name, ctx.system.getD `verso, role⟩, context := ctx
    }
    Json.mkObj [
      ("value", toJson model),
      ("result", Json.mkObj [("status", Json.str status), ("localComplete", Json.bool localComplete)]),
      ("declarations", Json.arr #[]),
      ("ordinaryNative", Json.bool (ctx.system == some `lean)),
      ("documents", Json.arr (if ctx.system.isNone then #[reportedDocumentJson `verso] else #[]))
    ]
  let mkReq (req : Informal.Validation.Requirement) (localStatus finalStatus : String)
      (blockedBy : Array Json := #[]) : Json :=
    Json.mkObj [
      ("value", toJson req),
      ("localResult", Json.mkObj [
        ("status", Json.str localStatus),
        ("localComplete", Json.bool (localStatus == "complete")),
        ("blockedBy", Json.arr #[]),
        ("diagnostics", Json.arr #[])
      ]),
      ("result", Json.mkObj [
        ("status", Json.str finalStatus),
        ("localComplete", Json.bool (finalStatus == "complete")),
        ("blockedBy", Json.arr blockedBy),
        ("diagnostics", Json.arr #[])
      ])
    ]
  let mkDetails (reals reqs uses : Array Json) : Json :=
    let ordinaryNativeReqs := reqs.filterMap fun r => jsonField? r "value" >>= (jsonField? · "key")
    Json.mkObj [
      ("assessment", Json.mkObj [
        ("realizations", Json.arr reals),
        ("translations", Json.arr #[]),
        ("requirements", Json.arr reqs)
      ]),
      ("nativeLocalSummary", Json.mkObj [
        ("ordinaryNativeRequirements", Json.arr ordinaryNativeReqs)
      ]),
      ("uses", Json.arr uses),
      ("sourceDiagnostics", Json.arr #[])
    ]
  let auditNatReal : Informal.Realizations.RealizationKey := ⟨label "audit_nat", `impl_real, `lean, `implementation⟩
  let auditNatObj : Informal.Realizations.ObjectKey := ⟨leanCtx `P, "Audit.auditNat"⟩
  let auditNatDetails := mkDetails
    #[mkReal (label "audit_nat") `impl_real (leanCtx `P) `implementation "pending" false]
    #[mkReq {
        key := ⟨.declaration auditNatReal auditNatObj, `implementation⟩
        expected := .check Informal.Validation.NativeLean.bodyValidator
        coverage := .dependencyClosure
      } "pending" "pending"]
    #[]
  let auditViaStmtReal : Informal.Realizations.RealizationKey := ⟨label "audit_via", `stmt_real, `lean, `statement⟩
  let auditViaProofReal : Informal.Realizations.RealizationKey := ⟨label "audit_via", `stmt_real, `lean, `proof⟩
  let auditViaObj : Informal.Realizations.ObjectKey := ⟨leanCtx `P, "Audit.auditVia"⟩
  let auditViaDetails := mkDetails
    #[
      mkReal (label "audit_via") `stmt_real (leanCtx `P) `statement "complete" true,
      mkReal (label "audit_via") `stmt_real (leanCtx `P) `proof "pending" false
    ]
    #[
      mkReq {
        key := ⟨.declaration auditViaStmtReal auditViaObj, `statement⟩
        expected := .check Informal.Validation.NativeLean.statementValidator
        coverage := .dependencyClosure
      } "complete" "complete",
      mkReq {
        key := ⟨.declaration auditViaProofReal auditViaObj, `proof⟩
        expected := .check Informal.Validation.NativeLean.bodyValidator
        coverage := .dependencyClosure
      } "pending" "pending"
    ]
    #[]
  let auditGapStmtReal : Informal.Realizations.RealizationKey := ⟨label "audit_gap", `stmt_real, `lean, `statement⟩
  let auditGapProofReal : Informal.Realizations.RealizationKey := ⟨label "audit_gap", `stmt_real, `lean, `proof⟩
  let auditGapObj : Informal.Realizations.ObjectKey := ⟨leanCtx `P, "Audit.auditGap"⟩
  let auditGapDetails := mkDetails
    #[
      mkReal (label "audit_gap") `stmt_real (leanCtx `P) `statement "complete" true,
      mkReal (label "audit_gap") `stmt_real (leanCtx `P) `proof "pending" false
    ]
    #[
      mkReq {
        key := ⟨.declaration auditGapStmtReal auditGapObj, `statement⟩
        expected := .check Informal.Validation.NativeLean.statementValidator
        coverage := .dependencyClosure
      } "complete" "complete",
      mkReq {
        key := ⟨.declaration auditGapProofReal auditGapObj, `proof⟩
        expected := .check Informal.Validation.NativeLean.bodyValidator
        coverage := .dependencyClosure
      } "pending" "pending"
    ]
    #[]
  let offsiteOkReqKey : Informal.Realizations.RequirementKey :=
    ⟨.declaration ⟨label "offsite_complete_thm", `stmt_real, `lean, `statement⟩ ⟨leanCtx `P, "Other.completeThm"⟩, `statement⟩
  let offsiteCompleteDetails := mkDetails
    #[mkReal (label "uses_offsite_complete") `stmt_real (leanCtx `P) `statement "complete" true]
    #[mkReq {
        key := ⟨.declaration ⟨label "uses_offsite_complete", `stmt_real, `lean, `statement⟩ ⟨leanCtx `P, "Audit.usesOffsiteOk"⟩, `statement⟩
        expected := .check Informal.Validation.NativeLean.statementValidator
        coverage := .dependencyClosure
      } "complete" "complete"]
    #[Json.mkObj [
      ("source", toJson (label "uses_offsite_complete")),
      ("sourceOrigin", toJson `stmt_real),
      ("sourceContext", toJson (some (leanCtx `P))),
      ("owner", toJson Informal.Realizations.UseOwner.concept),
      ("axis", toJson `statement),
      ("reference", Json.mkObj [("label", toJson (label "offsite_complete_thm")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
      ("defaultVisible", Json.bool true),
      ("selectedByOrdinaryNative", Json.bool true),
      ("selectionComplete", Json.bool true),
      ("unfinishedRequirements", Json.arr #[]),
      ("selection", Json.mkObj [("ok", Json.arr #[toJson offsiteOkReqKey])])
    ]]
  let offsiteBadReqKey : Informal.Realizations.RequirementKey :=
    ⟨.declaration ⟨label "offsite_incomplete_thm", `proof_real, `lean, `proof⟩ ⟨leanCtx `P, "Other.incompleteThm"⟩, `proof⟩
  let offsiteIncompleteDetails := mkDetails
    #[mkReal (label "uses_offsite_incomplete") `proof_real (leanCtx `P) `proof "blocked" true]
    #[mkReq {
        key := ⟨.declaration ⟨label "uses_offsite_incomplete", `proof_real, `lean, `proof⟩ ⟨leanCtx `P, "Audit.usesOffsiteBad"⟩, `proof⟩
        expected := .check Informal.Validation.NativeLean.bodyValidator
        coverage := .dependencyClosure
      } "complete" "blocked" #[toJson offsiteBadReqKey]]
    #[Json.mkObj [
      ("source", toJson (label "uses_offsite_incomplete")),
      ("sourceOrigin", toJson `proof_real),
      ("sourceContext", toJson (some (leanCtx `P))),
      ("owner", toJson Informal.Realizations.UseOwner.concept),
      ("axis", toJson `proof),
      ("reference", Json.mkObj [("label", toJson (label "offsite_incomplete_thm")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
      ("defaultVisible", Json.bool true),
      ("selectedByOrdinaryNative", Json.bool true),
      ("selectionComplete", Json.bool false),
      ("unfinishedRequirements", Json.arr #[toJson offsiteBadReqKey]),
      ("selection", Json.mkObj [("ok", Json.arr #[toJson offsiteBadReqKey])])
    ]]
  let missingTargetDetails := mkDetails
    #[mkReal (label "uses_missing_target") `statement_real (leanCtx `P) `statement "blocked" true]
    #[mkReq {
        key := ⟨.declaration ⟨label "uses_missing_target", `statement_real, `lean, `statement⟩ ⟨leanCtx `P, "Audit.usesMissing"⟩, `statement⟩
        expected := .check Informal.Validation.NativeLean.statementValidator
        coverage := .dependencyClosure
      } "complete" "blocked"]
    #[Json.mkObj [
      ("source", toJson (label "uses_missing_target")),
      ("sourceOrigin", toJson `statement_real),
      ("sourceContext", toJson (some (leanCtx `P))),
      ("owner", toJson Informal.Realizations.UseOwner.concept),
      ("axis", toJson `statement),
      ("reference", Json.mkObj [("label", toJson (label "genuinely_missing")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
      ("defaultVisible", Json.bool true),
      ("selectedByOrdinaryNative", Json.bool true),
      ("selection", Json.mkObj [("error", Json.mkObj [
        ("code", Json.str "missing-target"),
        ("subject", Json.str "genuinely_missing"),
        ("message", Json.str "Unknown blueprint label")
      ])])
    ]]
  let dualProjReqKey : Informal.Realizations.RequirementKey :=
    ⟨.declaration ⟨label "offsite_dual_proj", `stmt_real, `lean, `statement⟩ ⟨leanCtx `P, "Other.dualProj"⟩, `statement⟩
  let dualProjDetails := mkDetails
    #[mkReal (label "dual_project_offsite") `stmt_real (leanCtx `P) `statement "complete" true]
    #[mkReq {
        key := ⟨.declaration ⟨label "dual_project_offsite", `stmt_real, `lean, `statement⟩ ⟨leanCtx `P, "Audit.dualProj"⟩, `statement⟩
        expected := .check Informal.Validation.NativeLean.statementValidator
        coverage := .dependencyClosure
      } "complete" "complete"]
    #[
      Json.mkObj [
        ("source", toJson (label "dual_project_offsite")),
        ("sourceOrigin", toJson `stmt_real),
        ("sourceContext", toJson (some (leanCtx `P))),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", toJson `statement),
        ("reference", Json.mkObj [("label", toJson (label "offsite_dual_proj")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool true),
        ("selectionComplete", Json.bool true),
        ("unfinishedRequirements", Json.arr #[]),
        ("selection", Json.mkObj [("ok", Json.arr #[toJson dualProjReqKey])])
      ],
      Json.mkObj [
        ("source", toJson (label "dual_project_offsite")),
        ("sourceOrigin", toJson `blueprintFixtures),
        ("sourceContext", toJson (some (leanCtx `OtherProj))),
        ("owner", toJson Informal.Realizations.UseOwner.concept),
        ("axis", toJson `statement),
        ("reference", Json.mkObj [("label", toJson (label "offsite_dual_proj")), ("origin", Json.str "manual"), ("intent", Json.str "regular")]),
        ("defaultVisible", Json.bool true),
        ("selectedByOrdinaryNative", Json.bool false),
        ("selection", Json.mkObj [("error", Json.mkObj [
          ("code", Json.str "missing-native-contract"),
          ("subject", Json.str "offsite_dual_proj"),
          ("message", Json.str "No native contract in OtherProj")
        ])])
      ]
    ]
  let assessmentFor (name : Name) : Option Informal.Realizations.NodeAssessment :=
    if name == label "audit_nat" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := false,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := auditNatDetails
      }
    else if name == label "audit_via" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := some false, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := auditViaDetails
      }
    else if name == label "audit_gap" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := false,
        proofRoleComplete := some false, requiredComplete := false,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := auditGapDetails
      }
    else if name == label "uses_offsite_complete" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := true,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := offsiteCompleteDetails
      }
    else if name == label "uses_offsite_incomplete" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := true, nativeBodyComplete := true,
        proofRoleComplete := some true, requiredComplete := false,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := true, proofDependenciesComplete := false,
        details := offsiteIncompleteDetails
      }
    else if name == label "uses_missing_target" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := false,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := false, proofDependenciesComplete := false,
        details := missingTargetDetails
      }
    else if name == label "dual_project_offsite" then
      some {
        hasNativeDeclarations := true, nativeStatementComplete := true,
        hasNativeBodyRequirement := false, nativeBodyComplete := false,
        proofRoleComplete := none, requiredComplete := true,
        selectedLeanUseCount := 1,
        statementDependenciesComplete := true, proofDependenciesComplete := true,
        details := dualProjDetails
      }
    else
      none
  withNodeRows {
    previews := #[
      {
        key := "informal:audit_nat:statement", targetKind := .block, label := label "audit_nat",
        facet := .statement, kind := some .definition, title := "Audit Nat",
        codeData := some {
          externalChecks := #[(`Audit.auditNat, some (.incomplete {
            knownSorry := #[{ location := .proof, origin := .direct, refs? := some 1 }]
          }))]
        }
      },
      {
        key := "informal:audit_via:statement", targetKind := .block, label := label "audit_via",
        facet := .statement, kind := some .theorem, title := "Audit via dependency",
        codeData := some {
          externalChecks := #[(`Audit.auditVia, some (.incomplete {
            knownSorry := #[{ location := .proof, origin := .dependency }]
          }))]
        }
      },
      {
        key := "informal:audit_gap:statement", targetKind := .block, label := label "audit_gap",
        facet := .statement, kind := some .theorem, title := "Audit direct gap",
        codeData := some {
          externalChecks := #[(`Audit.auditGap, some (.incomplete {
            knownSorry := #[{ location := .proof, origin := .direct, refs? := some 1 }]
          }))]
        }
      },
      {
        key := "informal:uses_offsite_complete:statement", targetKind := .block, label := label "uses_offsite_complete",
        facet := .statement, kind := some .theorem, title := "Uses off-site complete",
        statementUses := #[{ label := label "offsite_complete_thm" }]
      },
      {
        key := "informal:uses_offsite_incomplete:statement", targetKind := .block, label := label "uses_offsite_incomplete",
        facet := .statement, kind := some .theorem, title := "Uses off-site incomplete",
        proofUses := #[{ label := label "offsite_incomplete_thm" }]
      },
      {
        key := "informal:uses_missing_target:statement", targetKind := .block, label := label "uses_missing_target",
        facet := .statement, kind := some .theorem, title := "Uses genuinely missing target",
        statementUses := #[{ label := label "genuinely_missing" }]
      },
      {
        key := "informal:dual_project_offsite:statement", targetKind := .block, label := label "dual_project_offsite",
        facet := .statement, kind := some .theorem, title := "Uses off-site target across two projects",
        statementUses := #[{ label := label "offsite_dual_proj" }]
      }
    ]
  } assessmentFor

/-- info: true -/
#guard_msgs in
#eval show Bool from
  match
    executeQuery astraRound3Manifest ["frontier", "audit_nat"],
    executeQuery astraRound3Manifest ["frontier", "audit_via"],
    executeQuery astraRound3Manifest ["frontier", "audit_gap"],
    executeQuery astraRound3Manifest ["frontier", "uses_offsite_complete"],
    executeQuery astraRound3Manifest ["frontier", "uses_offsite_incomplete"],
    executeQuery astraRound3Manifest ["frontier", "uses_missing_target"],
    executeQuery astraRound3Manifest ["frontier", "dual_project_offsite"],
    executeQuery astraRound3Manifest ["prose-backlog"] with
  | .ok fNat, .ok fVia, .ok fGap, .ok fOffOk, .ok fOffBad, .ok fMiss, .ok fDualProj, .ok pbR3 =>
      -- R3-1: `def auditNat := by sorry` keeps scheduling stage `statement` and recommends `complete-native-implementation`
      let r1Ok :=
        (jsonArrayField? fNat "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any fun a =>
            jsonStringField? a "kind" == some "complete-native-implementation" &&
            jsonStringField? a "nextStep" == some "statement"
      -- R3-2a: `auditVia` with dependency-only sorry recommends `resolve-dependency-sorry`
      let r2ViaOk :=
        (jsonArrayField? fVia "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any fun a => jsonStringField? a "kind" == some "resolve-dependency-sorry"
      -- R3-2b: `auditGap` with direct sorry retains `complete-native-proof`
      let r2GapOk :=
        (jsonArrayField? fGap "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any fun a => jsonStringField? a "kind" == some "complete-native-proof"
      -- R3-3a: Complete off-site registered dependency stays visible as `off-site-complete`
      -- without polluting `unfinishedSelectedUses` or emitting `resolve-missing-target`
      let r3OffOk :=
        (jsonField? fOffOk "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "unfinishedSelectedUses")).any
          (·.isEmpty) &&
        (jsonArrayField? fOffOk "unresolvedPrerequisites").any (fun rows =>
          rows.size == 1 &&
          (rows[0]?).any fun r =>
            jsonStringField? r "label" == some "offsite_complete_thm" &&
            jsonStringField? r "reason" == some "off-site-complete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (jsonArrayField? fOffOk "nextActions").any (·.isEmpty)
      -- R3-3b: Incomplete off-site dependency surfaces in `unfinishedSelectedUses` and `unresolvedPrerequisites`
      -- as `off-site-incomplete` without emitting `resolve-missing-target`
      let r3OffBadOk :=
        (jsonField? fOffBad "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "unfinishedSelectedUses")).any (fun uses =>
          uses.size == 1 &&
          (uses[0]?).any fun u =>
            jsonStringField? u "targetLabel" == some "offsite_incomplete_thm" &&
            jsonStringField? u "targetState" == some "off-site-incomplete" &&
            (jsonArrayField? u "unfinishedRequirementKeys").any (·.size == 1)) &&
        (jsonArrayField? fOffBad "unresolvedPrerequisites").any (fun rows =>
          rows.size == 1 &&
          (rows[0]?).any fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (jsonArrayField? fOffBad "nextActions").any (fun actions =>
          actions.all fun a => jsonStringField? a "kind" != some "resolve-missing-target")
      -- R3-3c: Genuinely unregistered label (`selection.error.code = missing-target`) emits `resolve-missing-target`
      let r3MissOk :=
        (jsonField? fMiss "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "failedUses")).any (fun uses =>
          uses.size == 1 &&
          (uses[0]?).any fun u =>
            jsonStringField? u "code" == some "missing-target" &&
            jsonStringField? u "axis" == some "statement" && (jsonField? u "role").isNone) &&
        (jsonArrayField? fMiss "unresolvedPrerequisites").any (fun rows =>
          rows.size == 1 &&
          (rows[0]?).any fun r =>
            jsonStringField? r "reason" == some "missing-target" &&
            jsonStringField? r "diagnosticCode" == some "missing-target") &&
        (jsonArrayField? fMiss "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any fun a =>
            jsonStringField? a "kind" == some "resolve-missing-target" &&
            jsonStringField? a "label" == some "genuinely_missing"
      -- R3-3d: A successful native selection in project P must not hide a failed selection
      -- (`missing-native-contract`) on the same axis in project OtherProj; prose-backlog
      -- unresolvedReferences includes off-site-incomplete, missing-target, and off-site-error
      -- while omitting resolved off-site-complete references
      let r3DualProjOk :=
        (jsonArrayField? fDualProj "unresolvedPrerequisites").any fun rows =>
          rows.size == 1 &&
          (rows[0]?).any fun r =>
            jsonStringField? r "label" == some "offsite_dual_proj" &&
            jsonStringField? r "reason" == some "off-site-error" &&
            jsonStringField? r "diagnosticCode" == some "missing-native-contract"
      let r3BacklogOk :=
        jsonNatField? pbR3 "capturedNodeCount" == some 7 &&
        jsonNatField? pbR3 "totalCount" == some 0 &&
        jsonNatField? pbR3 "unresolvedReferenceCount" == some 3 &&
        (jsonArrayField? pbR3 "unresolvedReferences").any fun refs =>
          refs.size == 3 &&
          !jsonArrayHasStringField refs "label" "offsite_complete_thm" &&
          (refs.find? (fun r => jsonStringField? r "label" == some "offsite_incomplete_thm")).any (fun r =>
            jsonStringField? r "referringLabel" == some "uses_offsite_incomplete" &&
            jsonStringField? r "reason" == some "off-site-incomplete") &&
          (refs.find? (fun r => jsonStringField? r "label" == some "genuinely_missing")).any (fun r =>
            jsonStringField? r "referringLabel" == some "uses_missing_target" &&
            jsonStringField? r "reason" == some "missing-target" &&
            jsonStringField? r "diagnosticCode" == some "missing-target") &&
          (refs.find? (fun r => jsonStringField? r "label" == some "offsite_dual_proj")).any (fun r =>
            jsonStringField? r "referringLabel" == some "dual_project_offsite" &&
            jsonStringField? r "reason" == some "off-site-error" &&
            jsonStringField? r "diagnosticCode" == some "missing-native-contract")
      r1Ok && r2ViaOk && r2GapOk && r3OffOk && r3OffBadOk && r3MissOk && r3DualProjOk && r3BacklogOk
  | _, _, _, _, _, _, _, _ => false

-- Live end-to-end Manual capture + site generation + `vbp query` regression covering
-- all three Production Astra live-capture counterexamples:
-- (1) `def liveAuditNat : Nat := by sorry` -> `nextStep = "statement"`, action `complete-native-implementation`
-- (2) `theorem liveAuditVia : True := liveAuditGap` -> `resolve-dependency-sorry`, while
--     `liveAuditGap` retains `complete-native-proof`
-- (3) rendered theorem using a complete theorem registered in a separate, unrendered `#docs` chapter
--     vs a genuinely unregistered label (`selection.error.code = "missing-target"`).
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
    node, owner := .realization `QueryEditionA `lean (some `proof), axis := `proof
    reference := { label := Name.mkSimple "live-audit-cross-project-missing", targetOrigin := some `QueryEditionB }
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
  let fNat ← query ["frontier", "live-audit-nat"]
  let fBlocked ← query ["frontier", "live-audit-blocked-impl"]
  let target? := jsonField? fBlocked "target"
  unless (target?.bind (jsonField? · "assessment")).any (fun status =>
      jsonStringField? status "state" == some "native-blocked" &&
      jsonField? status "actionableStage" == some .null) &&
      (jsonArrayField? fBlocked "nextActions").any (·.all (fun action =>
        jsonStringField? action "label" != some "live-audit-blocked-impl")) do
    throw <| IO.userError s!"Frontier scheduled a blocked implementation: {fBlocked.compress}"
  let frontier (label : String) : IO Json := do
    let (output, code) ← IO.FS.withIsolatedStreams <|
      VersoBlueprint.Vbp.Main.main ["query", "--site", site.toString, "frontier", label]
    unless code == 0 do throw <| IO.userError s!"Frontier query failed for {label}: {output}"
    IO.ofExcept (Json.parse output)
  let actionsFor (frontier : Json) (label : String) : Array Json :=
    ((jsonArrayField? frontier "nextActions").getD #[]).filter (fun a =>
      jsonStringField? a "label" == some label)
  let mixedBlocked ← frontier "live-audit-mixed-blocked"
  let mixedParent ← frontier "live-audit-mixed-parent"
  for result in #[mixedBlocked, mixedParent] do
    let mixedActions := actionsFor result "live-audit-mixed-blocked"
    unless mixedActions.size == 1 && mixedActions.any (fun action =>
        jsonStringField? action "kind" == some "resolve-dependency-sorry" &&
        jsonStringField? action "nextStep" == some "statement") &&
        (actionsFor result "live-audit-gap").any (fun action =>
          jsonStringField? action "kind" == some "complete-native-proof") do
      throw <| IO.userError s!"Frontier chose work on the blocked body over its statement: {result.compress}"
  let failing := jsonField? mixedBlocked "target" >>= (jsonField? · "localGaps") >>=
    (jsonArrayField? · "failingRequirements")
  let blockers (role : String) := failing.bind (·.find? (fun row =>
    (jsonField? row "key" >>= (jsonStringField? · "name")) == some role)) >>=
    (jsonArrayField? · "blockedBy")
  unless blockers "statement" == some #[] && (blockers "implementation").any (fun keys =>
      keys.size == 2 && jsonArrayHasStringField keys "name" "statement" &&
      jsonArrayHasStringField keys "name" "proof") do
    throw <| IO.userError s!"Frontier lost the per-contract blockers: {mixedBlocked.compress}"
  let typeHole ← frontier "live-audit-type-hole"
  let typeActions := actionsFor typeHole "live-audit-type-hole"
  unless typeActions.size == 1 && typeActions.any (fun action =>
      jsonStringField? action "kind" == some "formalize-native-statement" &&
      jsonStringField? action "nextStep" == some "statement") do
    throw <| IO.userError s!"Frontier lost the direct type hole: {typeHole.compress}"
  let editions ← query ["node-compact", "live-audit-editions"]
  let prose := jsonField? editions "status" >>= (jsonField? · "proseCorrespondence") >>=
    (jsonArrayField? · "proseRealizations")
  for (origin, format) in #[("QueryEditionA", "docstring"), ("QueryEditionB", "versodocstring")] do
    let label := "live-audit-editions"
    let key : Informal.Realizations.RealizationKey :=
      ⟨Name.mkSimple label, origin.toName, format.toName, `statement⟩
    unless prose.any (·.any (fun row =>
        jsonField? row "key" == some (toJson key) && jsonStringField? row "origin" == some origin &&
        jsonStringField? row "format" == some format && jsonStringField? row "role" == some "statement" &&
        jsonStringField? row "address" == some key.address &&
        (jsonField? row "name").isNone)) do
      throw <| IO.userError s!"Compact query lost a structured realization key: {editions.compress}"
  let editionFrontier ← query ["frontier", "live-audit-editions"]
  let failed := jsonField? editionFrontier "target" >>= (jsonField? · "inheritedBlockers") >>=
    (jsonArrayField? · "failedUses")
  unless failed.any (fun uses => uses.size == 1 && uses.any (fun use =>
      jsonStringField? use "code" == some "missing-target" &&
      jsonStringField? use "targetLabel" == some "live-audit-cross-project-missing" &&
      jsonStringField? use "sourceOrigin" == some "QueryEditionA" &&
      jsonStringField? use "effectiveTargetOrigin" == some "QueryEditionB" &&
      (jsonField? use "sourceContext" >>= (jsonStringField? · "project")) == some "QueryEditionA")) do
    throw <| IO.userError s!"Frontier lost the origins of a failed cross-project use: {editionFrontier.compress}"
  let fGap ← query ["frontier", "live-audit-gap"]
  let fVia ← query ["frontier", "live-audit-via"]
  let fInlineVia ← query ["frontier", "live-audit-inline-via"]
  let fInlineGap ← query ["frontier", "live-audit-inline-gap"]
  let fBadSpec ← query ["frontier", "live-audit-bad-spec"]
  let fMixed ← query ["frontier", "live-audit-mixed-spec-impl"]
  let fMixedAxis ← query ["frontier", "live-audit-mixed-axis"]
  let fOff ← query ["frontier", "live-audit-offsite-consumer"]
  let fMiss ← query ["frontier", "live-audit-missing-consumer"]
  let fProseOff ← query ["frontier", "live-audit-prose-offsite-sorry"]
  let fDualOff ← query ["frontier", "live-audit-dual-axis-offsite"]
  let fUnresProof ← query ["frontier", "live-audit-unresolved-proof-node"]
  let fAltBefore ← query ["frontier", "live-audit-authored-alt-before"]
  let fAltAfter ← query ["frontier", "live-audit-authored-alt-after"]
  let fAltBlocker ← query ["frontier", "live-audit-authored-alt-blocker"]
  let fUnresAuth ← query ["frontier", "live-audit-unresolved-plus-authored-proof"]
  let pbLive ← query ["prose-backlog"]
  unless (jsonArrayField? fNat "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a =>
        jsonStringField? a "kind" == some "complete-native-implementation" &&
        jsonStringField? a "nextStep" == some "statement")) do
    throw <| IO.userError s!"Live audit failed for live-audit-nat: {fNat.compress}"
  unless (jsonArrayField? fGap "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a => jsonStringField? a "kind" == some "complete-native-proof")) do
    throw <| IO.userError s!"Live audit failed for live-audit-gap: {fGap.compress}"
  unless (jsonArrayField? fVia "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-dependency-sorry")) do
    throw <| IO.userError s!"Live audit failed for live-audit-via: {fVia.compress}"
  unless (jsonArrayField? fInlineVia "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-dependency-sorry")) do
    throw <| IO.userError s!"Live audit failed for live-audit-inline-via: {fInlineVia.compress}"
  unless (jsonArrayField? fInlineGap "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a => jsonStringField? a "kind" == some "complete-native-proof")) do
    throw <| IO.userError s!"Live audit failed for live-audit-inline-gap: {fInlineGap.compress}"
  unless (jsonArrayField? fBadSpec "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-dependency-sorry")) do
    throw <| IO.userError s!"Live audit failed for live-audit-bad-spec: {fBadSpec.compress}"
  unless (jsonArrayField? fMixed "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a =>
        jsonStringField? a "kind" == some "complete-native-implementation" &&
        jsonStringField? a "nextStep" == some "statement")) do
    throw <| IO.userError s!"Live audit failed for live-audit-mixed-spec-impl: {fMixed.compress}"
  unless (jsonArrayField? fMixedAxis "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a =>
        jsonStringField? a "kind" == some "resolve-dependency-sorry" &&
        jsonStringField? a "nextStep" == some "statement" &&
        (jsonStringField? a "reason").any (fun r =>
          r.contains "active native check has an admitted Lean dependency" &&
          !r.contains "no direct sorry in this declaration"))) do
    throw <| IO.userError s!"Live audit failed for live-audit-mixed-axis: {fMixedAxis.compress}"
  unless (jsonField? fOff "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "unfinishedSelectedUses")).any (·.isEmpty) &&
      (jsonArrayField? fOff "unresolvedPrerequisites").any (fun rows =>
        rows.size == 1 &&
        (rows[0]?).any (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-complete" &&
          jsonStringField? r "reason" == some "off-site-complete" &&
          jsonStringField? r "capturedSelection" == some "ok")) &&
      (jsonArrayField? fOff "nextActions").any (·.isEmpty) do
    throw <| IO.userError s!"Live audit failed for live-audit-offsite-consumer: {fOff.compress}"
  unless (jsonField? fMiss "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "failedUses")).any (fun uses =>
        uses.any (fun u => jsonStringField? u "code" == some "missing-target")) &&
      (jsonArrayField? fMiss "unresolvedPrerequisites").any (fun rows =>
        rows.size == 1 &&
        (rows[0]?).any (fun r =>
          jsonStringField? r "label" == some "live-audit-genuinely-missing" &&
          jsonStringField? r "reason" == some "missing-target")) &&
      (jsonArrayField? fMiss "nextActions").any (fun actions =>
        actions.any (fun a =>
          jsonStringField? a "kind" == some "resolve-missing-target" &&
          jsonStringField? a "label" == some "live-audit-genuinely-missing")) do
    throw <| IO.userError s!"Live audit failed for live-audit-missing-consumer: {fMiss.compress}"
  unless jsonNatField? pbLive "totalCount" == some 2 &&
      jsonNatField? pbLive "readyCount" == some 1 &&
      jsonNatField? pbLive "unresolvedReferenceCount" == some 8 &&
      (jsonArrayField? pbLive "entries").any (fun entries =>
        entries.size == 2 &&
        (entries.find? (fun e => jsonStringField? e "label" == some "live-audit-prose-offsite-sorry")).any (fun e =>
          jsonBoolField? e "readyForFormalization" == some false &&
          (jsonArrayField? e "openPrerequisites").any (fun ps =>
            ps.size == 1 &&
            (ps[0]?).any (fun p =>
              jsonStringField? p "label" == some "live-audit-offsite-sorry" &&
              jsonStringField? p "state" == some "off-site-incomplete")))) &&
      (jsonArrayField? pbLive "unresolvedReferences").any (fun refs =>
        refs.size == 8 &&
        !jsonArrayHasStringField refs "label" "live-audit-offsite-complete" &&
        refs.any (fun r =>
          jsonStringField? r "label" == some "live-audit-cross-project-missing" &&
          jsonStringField? r "referringLabel" == some "live-audit-editions" &&
          jsonStringField? r "reason" == some "missing-target") &&
        (refs.find? (fun r => jsonStringField? r "label" == some "live-audit-genuinely-missing")).any (fun r =>
          jsonStringField? r "referringLabel" == some "live-audit-missing-consumer" &&
          jsonStringField? r "reason" == some "missing-target" &&
          jsonStringField? r "diagnosticCode" == some "missing-target") &&
        (refs.find? (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "referringLabel" == some "live-audit-prose-offsite-sorry")).any (fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (refs.find? (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "referringLabel" == some "live-audit-unresolved-proof-node")).any (fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (refs.find? (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "referringLabel" == some "live-audit-authored-alt-before")).any (fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (refs.find? (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "referringLabel" == some "live-audit-authored-alt-after")).any (fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (refs.find? (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "referringLabel" == some "live-audit-unresolved-plus-authored-proof")).any (fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "capturedSelection" == some "ok") &&
        (refs.find? (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "referringLabel" == some "live-audit-dual-axis-offsite")).any (fun r =>
            jsonStringField? r "reason" == some "off-site-incomplete" &&
            jsonStringField? r "origin" == some "manual" &&
            jsonStringField? r "intent" == some "auxiliary" &&
            (jsonArrayField? r "axes").any (fun ax =>
              ax.size == 1 && jsonArrayContainsString ax "proof") &&
            (jsonArrayField? r "axisOutcomes").any (fun outs =>
              outs.size == 2 &&
              (outs.find? (fun o => jsonStringField? o "axis" == some "statement")).any (fun o =>
                jsonStringField? o "origin" == some "automatic" &&
                jsonStringField? o "intent" == some "regular" &&
                jsonStringField? o "reason" == some "off-site-complete") &&
              (outs.find? (fun o => jsonStringField? o "axis" == some "proof")).any (fun o =>
                jsonStringField? o "origin" == some "manual" &&
                jsonStringField? o "intent" == some "auxiliary" &&
                jsonStringField? o "reason" == some "off-site-incomplete")))) do
    throw <| IO.userError s!"Live audit failed for prose-backlog unresolvedReferences: {pbLive.compress}"
  unless (jsonArrayField? fAltBefore "unresolvedPrerequisites").any (fun rows =>
        (rows.find? (fun r => jsonStringField? r "label" == some "live-audit-offsite-sorry")).any (fun r =>
          jsonStringField? r "reason" == some "off-site-incomplete" &&
          jsonStringField? r "capturedSelection" == some "ok") &&
        (rows.find? (fun r => jsonStringField? r "label" == some "live-audit-offsite-complete")).any (fun r =>
          jsonStringField? r "reason" == some "off-site-complete")) do
    throw <| IO.userError s!"Live audit failed for live-audit-authored-alt-before: {fAltBefore.compress}"
  unless (jsonArrayField? fAltAfter "unresolvedPrerequisites").any (fun rows =>
        (rows.find? (fun r => jsonStringField? r "label" == some "live-audit-offsite-sorry")).any (fun r =>
          jsonStringField? r "reason" == some "off-site-incomplete" &&
          jsonStringField? r "capturedSelection" == some "ok") &&
        (rows.find? (fun r => jsonStringField? r "label" == some "live-audit-offsite-complete")).any (fun r =>
          jsonStringField? r "reason" == some "off-site-complete")) do
    throw <| IO.userError s!"Live audit failed for live-audit-authored-alt-after: {fAltAfter.compress}"
  unless (jsonField? fAltBlocker "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "failedUses")).any (·.isEmpty) &&
      (jsonField? fAltBlocker "target" >>= (jsonField? · "inheritedBlockers") >>= (jsonArrayField? · "unfinishedSelectedUses")).any (·.isEmpty) do
    throw <| IO.userError s!"Live audit failed for live-audit-authored-alt-blocker: {fAltBlocker.compress}"
  unless (jsonArrayField? fUnresAuth "unresolvedPrerequisites").any (fun rows =>
        (rows.find? (fun r => jsonStringField? r "label" == some "live-audit-offsite-sorry")).any (fun r =>
          jsonStringField? r "reason" == some "off-site-incomplete" &&
          jsonStringField? r "capturedSelection" == some "ok")) &&
      (jsonField? fUnresAuth "target" >>= (jsonField? · "localGaps") >>= (jsonArrayField? · "failingRequirements")).any (fun reqs =>
        !reqs.isEmpty &&
        reqs.all (fun r => jsonBoolField? r "isNativeLean" == some false)) &&
      (jsonArrayField? fUnresAuth "nextActions").any (fun actions =>
        actions.size == 1 &&
        (actions[0]?).any (fun a =>
          jsonStringField? a "kind" == some "formalize-native-statement" &&
          jsonStringField? a "nextStep" == some "statement")) do
    throw <| IO.userError s!"Live audit failed for live-audit-unresolved-plus-authored-proof: {fUnresAuth.compress}"
  unless (jsonArrayField? fUnresProof "unresolvedPrerequisites").any (fun rows =>
        rows.size == 1 &&
        (rows[0]?).any (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "reason" == some "off-site-incomplete" &&
          jsonStringField? r "capturedSelection" == some "ok")) do
    throw <| IO.userError s!"Live audit failed for live-audit-unresolved-proof-node: {fUnresProof.compress}"
  unless (jsonArrayField? fProseOff "unresolvedPrerequisites").any (fun rows =>
        rows.size == 1 &&
        (rows[0]?).any (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "reason" == some "off-site-incomplete" &&
          jsonStringField? r "capturedSelection" == some "ok")) &&
      (jsonArrayField? fProseOff "nextActions").any (·.isEmpty) do
    throw <| IO.userError s!"Live audit failed for live-audit-prose-offsite-sorry: {fProseOff.compress}"
  unless (jsonArrayField? fDualOff "unresolvedPrerequisites").any (fun rows =>
        rows.size == 1 &&
        (rows[0]?).any (fun r =>
          jsonStringField? r "label" == some "live-audit-offsite-sorry" &&
          jsonStringField? r "reason" == some "off-site-incomplete" &&
          jsonStringField? r "origin" == some "manual" &&
          jsonStringField? r "intent" == some "auxiliary" &&
          (jsonArrayField? r "axes").any (fun ax =>
            ax.size == 1 && jsonArrayContainsString ax "proof") &&
          (jsonArrayField? r "axisOutcomes").any (·.size == 2))) do
    throw <| IO.userError s!"Live audit failed for live-audit-dual-axis-offsite: {fDualOff.compress}"
  let liveStats ← query ["stats"]
  let liveQueue ← query ["work-queue"]
  let liveBacklog ← query ["prose-backlog"]
  let queueCount := ((jsonArrayField? liveQueue "entries").map (·.size)).getD 999
  let backlogTotal := jsonNatField? liveBacklog "totalCount"
  let backlogReady := jsonNatField? liveBacklog "readyCount"
  let backlogUnres := jsonNatField? liveBacklog "unresolvedReferenceCount"
  let liveByState := jsonField? liveStats "byState"
  let stateSum := match liveByState with
    | some (.obj fields) =>
        fields.foldl (init := 0) fun acc _ v =>
          match fromJson? (α := Nat) v with
          | .ok n => acc + n
          | .error _ => acc
    | _ => 0
  unless jsonNatField? liveStats "statements" == some manifest.nodes.size &&
      jsonNatField? liveStats "capturedNodeCount" == some manifest.nodes.size &&
      jsonNatField? liveStats "uncapturedNodeCount" == some 0 &&
      jsonNatField? liveStats "actionableCount" == some queueCount &&
      jsonNatField? liveStats "proseOnlyCount" == backlogTotal &&
      jsonNatField? liveStats "readyProseCount" == backlogReady &&
      jsonNatField? liveStats "unresolvedReferenceCount" == backlogUnres &&
      backlogUnres.any (· > 0) &&
      stateSum == manifest.nodes.size &&
      (liveByState.bind (jsonNatField? · "prose-only")) == backlogTotal do
    throw <| IO.userError s!"Live audit stats census mismatch: stats={liveStats.compress} backlog={liveBacklog.compress}"

-- Regression tests for partial-coverage / public-import proof observations (`insufficient-coverage`
-- with `localStatus = "pending"`):
-- (1) `via_admitted_public` (`@[expose] public def viaAdmitted : True := admittedHelper`):
--     sole admission has `origin = dependency` alongside `admittedHelper` `bodyUnavailable` ->
--     must emit `resolve-dependency-sorry`;
-- (2) `via_hidden_admitted_public` (`public theorem viaHiddenAdmitted : True := admittedHelper`):
--     admission has `origin = unknown` behind hidden own body (`bodyUnavailable`) ->
--     must emit `resolve-verification-gap`;
-- (3) `direct_hole_partial_coverage` control: direct admission alongside a hidden dependency ->
--     retains `complete-native-proof`.
private def partialCoverageOriginManifest : ManifestFile :=
  let leanCtx : Informal.Realizations.Context := { system := some `lean, project := `P }
  let mkNodeDetails (nodeLabel : String) (declName : String) (status : Informal.Data.ProvedStatus) : Json :=
    let stmtReal : Informal.Realizations.Realization := {
      key := ⟨label nodeLabel, `stmt_real, `lean, `statement⟩, context := leanCtx
    }
    let proofReal : Informal.Realizations.Realization := {
      key := ⟨label nodeLabel, `proof_real, `lean, `proof⟩, context := leanCtx
    }
    let obj : Informal.Realizations.ObjectKey := ⟨leanCtx, declName⟩
    let stmtReq : Informal.Validation.Requirement := {
      key := ⟨.declaration stmtReal.key obj, `statement⟩
      expected := .check Informal.Validation.NativeLean.statementValidator
      coverage := .dependencyClosure
    }
    let proofReq : Informal.Validation.Requirement := {
      key := ⟨.declaration proofReal.key obj, `proof⟩
      expected := .check Informal.Validation.NativeLean.bodyValidator
      coverage := .dependencyClosure
    }
    let ev : Informal.Realizations.Report.EvidenceReport := {
      id := `proof_obs
      requirement := proofReq.key
      observation := .check {
        validator := Informal.Validation.NativeLean.bodyValidator
        declaration := some obj
        proposition := true
        outcome := .failed
        coverage := .subject
        explanation := status.reportJson.compress
      }
      suitability := some {
        matchesCurrentRequirement := false
        mismatch := some Informal.Realizations.DiagnosticCode.insufficientCoverage
      }
      selectedCurrentReview := false
    }
    Json.mkObj [
      ("assessment", Json.mkObj [
        ("realizations", Json.arr #[
          Json.mkObj [
            ("value", toJson stmtReal),
            ("result", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true)]),
            ("declarations", Json.arr #[]),
            ("ordinaryNative", Json.bool true)
          ],
          Json.mkObj [
            ("value", toJson proofReal),
            ("result", Json.mkObj [("status", Json.str "pending"), ("localComplete", Json.bool false)]),
            ("declarations", Json.arr #[]),
            ("ordinaryNative", Json.bool true)
          ]
        ]),
        ("translations", Json.arr #[]),
        ("requirements", Json.arr #[
          Json.mkObj [
            ("value", toJson stmtReq),
            ("localResult", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])]),
            ("result", Json.mkObj [("status", Json.str "complete"), ("localComplete", Json.bool true), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])])
          ],
          Json.mkObj [
            ("value", toJson proofReq),
            ("localResult", Json.mkObj [("status", Json.str "pending"), ("localComplete", Json.bool false), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])]),
            ("result", Json.mkObj [("status", Json.str "pending"), ("localComplete", Json.bool false), ("blockedBy", Json.arr #[]), ("diagnostics", Json.arr #[])])
          ]
        ]),
        ("evidence", Json.arr #[toJson ev])
      ]),
      ("nativeLocalSummary", Json.mkObj [
        ("ordinaryNativeRequirements", Json.arr #[toJson stmtReq.key, toJson proofReq.key])
      ]),
      ("uses", Json.arr #[]),
      ("sourceDiagnostics", Json.arr #[])
    ]
  let mkAssessment (details : Json) : Informal.Realizations.NodeAssessment := {
    hasNativeDeclarations := true, nativeStatementComplete := true,
    hasNativeBodyRequirement := true, nativeBodyComplete := false,
    proofRoleComplete := some false, requiredComplete := false,
    statementDependenciesComplete := true, proofDependenciesComplete := true,
    details
  }
  let viaAdmittedStatus : Informal.Data.ProvedStatus := .incomplete {
    knownSorry := #[{ location := .proof, origin := .dependency }]
    unverified := #[{ location := .proof, declaration := `Audit.admittedHelper, reason := .bodyUnavailable }]
  }
  let viaHiddenStatus : Informal.Data.ProvedStatus := .incomplete {
    knownSorry := #[{ location := .proof, origin := .unknown }]
    unverified := #[{ location := .proof, declaration := `Audit.viaHiddenAdmitted, reason := .bodyUnavailable }]
  }
  let directPartialStatus : Informal.Data.ProvedStatus := .incomplete {
    knownSorry := #[{ location := .proof, origin := .direct, refs? := some 1 }]
    unverified := #[{ location := .proof, declaration := `Audit.admittedHelper, reason := .bodyUnavailable }]
  }
  let assessmentFor (name : Name) : Option Informal.Realizations.NodeAssessment :=
    if name == label "via_admitted_public" then
      some (mkAssessment (mkNodeDetails "via_admitted_public" "Audit.viaAdmitted" viaAdmittedStatus))
    else if name == label "via_hidden_admitted_public" then
      some (mkAssessment (mkNodeDetails "via_hidden_admitted_public" "Audit.viaHiddenAdmitted" viaHiddenStatus))
    else if name == label "direct_hole_partial_coverage" then
      some (mkAssessment (mkNodeDetails "direct_hole_partial_coverage" "Audit.directHole" directPartialStatus))
    else
      none
  withNodeRows {
    previews := #[
      { key := "informal:via_admitted_public:statement", targetKind := .block, label := label "via_admitted_public",
        facet := .statement, kind := some .theorem, title := "Exposed def via hidden admitted helper" },
      { key := "informal:via_hidden_admitted_public:statement", targetKind := .block, label := label "via_hidden_admitted_public",
        facet := .statement, kind := some .theorem, title := "Hidden theorem via hidden admitted helper" },
      { key := "informal:direct_hole_partial_coverage:statement", targetKind := .block, label := label "direct_hole_partial_coverage",
        facet := .statement, kind := some .theorem, title := "Direct hole with hidden dependency" }
    ]
  } assessmentFor

/-- info: true -/
#guard_msgs in
#eval show Bool from
  match
    executeQuery partialCoverageOriginManifest ["frontier", "via_admitted_public"],
    executeQuery partialCoverageOriginManifest ["frontier", "via_hidden_admitted_public"],
    executeQuery partialCoverageOriginManifest ["frontier", "direct_hole_partial_coverage"] with
  | .ok fViaPub, .ok fHiddenPub, .ok fDirectPub =>
      let viaPubOk :=
        (jsonArrayField? fViaPub "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-dependency-sorry")
      let hiddenPubOk :=
        (jsonArrayField? fHiddenPub "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any (fun a => jsonStringField? a "kind" == some "resolve-verification-gap")
      let directPubOk :=
        (jsonArrayField? fDirectPub "nextActions").any fun actions =>
          actions.size == 1 &&
          (actions[0]?).any (fun a => jsonStringField? a "kind" == some "complete-native-proof")
      viaPubOk && hiddenPubOk && directPubOk
  | _, _, _ => false

-- Tests for `stats` census fields on uncaptured and partial-coverage manifests.
/-- info: true -/
#guard_msgs in
#eval show Bool from
  let uncapturedOk :=
    match executeQuery sampleManifest ["stats"] with
    | .ok json =>
        jsonNatField? json "statements" == some 2 &&
        jsonNatField? json "capturedNodeCount" == some 0 &&
        jsonNatField? json "uncapturedNodeCount" == some 2 &&
        jsonNatField? json "actionableCount" == some 0 &&
        jsonNatField? json "proseOnlyCount" == some 0 &&
        jsonNatField? json "readyProseCount" == some 0 &&
        jsonNatField? json "unresolvedReferenceCount" == some 0 &&
        jsonNatField? json "failedSelectionCount" == some 0 &&
        jsonNatField? json "failedNativeSelectionCount" == some 0 &&
        (jsonField? json "failedSelectionsByCode") == some (Json.mkObj []) &&
        (jsonField? json "byState" >>= (jsonNatField? · "uncaptured")) == some 2
    | .error _ => false
  let partialOk :=
    match executeQuery partialCoverageOriginManifest ["stats"] with
    | .ok json =>
        jsonNatField? json "statements" == some 3 &&
        jsonNatField? json "capturedNodeCount" == some 3 &&
        jsonNatField? json "uncapturedNodeCount" == some 0 &&
        jsonNatField? json "actionableCount" == some 3 &&
        jsonNatField? json "proseOnlyCount" == some 0 &&
        jsonNatField? json "readyProseCount" == some 0 &&
        jsonNatField? json "unresolvedReferenceCount" == some 0 &&
        jsonNatField? json "failedSelectionCount" == some 0 &&
        jsonNatField? json "failedNativeSelectionCount" == some 0 &&
        (jsonField? json "failedSelectionsByCode") == some (Json.mkObj []) &&
        (jsonField? json "byState" >>= (jsonNatField? · "native-actionable")) == some 3
    | .error _ => false
  uncapturedOk && partialOk

-- Exercise real capture and report JSON through the compact CLI, while keeping
-- the external translation's completed verdict fixed across document formats.
#eval show IO Unit from do
  let node := label "public_wire"
  let key : Informal.Realizations.RealizationKey := ⟨node, `prose, `verso, `statement⟩
  let leanKey : Informal.Realizations.RealizationKey := ⟨node, `blueprintFixtures, `lean, `proof⟩
  let source (base format : Name) : Informal.SourceData.SourceSelection := {
    destination := ⟨⟨node, base, format⟩, some `statement⟩
    document := ⟨⟨none, `P⟩, "fixture.txt"⟩
    source := .unavailable "Synthetic fixture has no source location"
    payload := .text "Same source bytes" }
  let raw (sources : Array Informal.SourceData.SourceSelection) : Informal.Realizations.Capture.Raw := {
    nodes := #[(node, { sources })], registered := ({} : NameSet).insert node
    facts := [], authored := #[], initialIssues := #[] }
  let capture (sources : Array Informal.SourceData.SourceSelection) :=
    Informal.Realizations.Capture.evaluate (Informal.Realizations.Capture.plan (raw sources)) {}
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
  let slashSnapshot ← IO.ofExcept <| (Informal.Realizations.Capture.evaluate
    (Informal.Realizations.Capture.plan slashRaw) {}).mapError reprStr
  unless (slashSnapshot.registry.realization? { key with node := slash }).isSome do
    throw <| IO.userError "Capture must publish an unambiguous label containing a slash"

  let fixture : ManifestFile := { previews := #[{
    key := "informal:public_wire:statement", targetKind := .block, label := node,
    facet := .statement, title := "Public wire fixture", kind := some .theorem }] }
  let mut reports := #[]
  for format in #[`verso, `markdown, `tex, `rust] do
    let snapshot ← IO.ofExcept (capture #[source key.origin format] |>.mapError reprStr)
    let report := Informal.Realizations.Report.ofNode snapshot.registry node
    reports := reports.push report
    let leanModel : Informal.Realizations.Report.RealizationReport := {
      value := { key := leanKey, context := ⟨some `lean, `P⟩ }
      result := { status := .complete }, declarations := #[], documents := #[], ordinaryNative := true }
    let key : Informal.Realizations.RealizationKey := { key with format }
    let translation : Informal.Translations.Translation := {
      key := ⟨`P, `correspondence⟩, kind := .correspondence, source := #[key], target := #[leanKey] }
    let report := { report with
      realizations := report.realizations.push leanModel
      translations := #[{ value := translation, result := { status := .complete } }] }
    let details := Json.mkObj [("assessment", toJson report)]
    let result ← IO.ofExcept <| executeQuery (withNodeRows fixture (fun _ => some { details }))
      ["node-compact", "public_wire"]
    let correspondence? := jsonField? result "status" >>= (jsonField? · "proseCorrespondence")
    let verified? := correspondence? >>= (jsonBoolField? · "hasVerifiedCorrespondence")
    let prose := format == `verso || format == `markdown
    unless verified? == some prose &&
        (correspondence? >>= (jsonArrayField? · (if prose then "proseRealizations" else "otherRealizations"))).any
          (·.any (fun row => jsonStringField? row "address" == some key.address &&
            jsonArrayField? row "formats" == some #[toJson format])) do
      throw <| IO.userError s!"Incorrect CLI correspondence for {format}: {result}"
  let some verso := reports[0]? | throw <| IO.userError "Missing Verso report"
  let some markdown := reports[1]? | throw <| IO.userError "Missing Markdown report"
  unless verso.realizations.map (·.value.key) != markdown.realizations.map (·.value.key) &&
      verso.documents.map (·.key) != markdown.documents.map (·.key) &&
      (verso.realizations[0]?.map (·.documents.map (·.format))) == some #[`verso] &&
      (markdown.realizations[0]?.map (·.documents.map (·.format))) == some #[`markdown] do
    throw <| IO.userError "The report must distinguish identical document keys by their format"

  for format in #[`verso, `markdown, `docstring, `versodocstring] do
    let row : Informal.Realizations.Report.RealizationReport := {
      value := { key := { key with format }, context := .prose `P }
      result := { status := .unassessed }, declarations := #[], documents := #[], ordinaryNative := false }
    let empty : Informal.Realizations.Report.SnapshotReport := default
    let report := { empty with realizations := #[row] }
    let details := Json.mkObj [("assessment", toJson report)]
    let result ← IO.ofExcept <| executeQuery (withNodeRows fixture (fun _ => some { details }))
      ["node-compact", "public_wire"]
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
    | throw <| IO.userError "Capture published colliding typed keys to the report"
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
    (Informal.Realizations.Capture.evaluate (Informal.Realizations.Capture.plan raw) {}).mapError reprStr
  let assessment := snapshot.assessmentFor node
  let manifest := withNodeRows { previews := #[{
    key := "informal:authored_native_alternative:statement", targetKind := .block, label := node,
    facet := .statement, title := "Authored native alternative", kind := some .theorem }] }
    (fun _ => some assessment)
  let result ← IO.ofExcept <| executeQuery manifest ["frontier", "authored_native_alternative"]
  let requirements? := jsonField? result "target" >>= (jsonField? · "localGaps") >>=
    (jsonArrayField? · "failingRequirements")
  unless requirements?.any (fun rows =>
      rows.size == 1 && rows.any (fun row => jsonBoolField? row "isNativeLean" == some false)) do
    throw <| IO.userError s!"Authored Lean alternative entered ordinary native blockers: {result}"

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
    let use (origin format : Name) : SourceData.UseDeclaration := {
      node := root, owner := .realization origin format (some `statement), axis := `statement,
      reference := { label := target } }
    let some _ ← Environment.contribute root {
      introduces := true, kind := some .lemma, sources := #[visible, hidden], uses := #[use `blueprintFixtures `verso, use `notes `docstring] }
      | throwError "Could not register the off-site dependency visibility fixture"
    let .ok snapshot ← Capture.capture | throwError "Could not capture the off-site visibility fixture"
    let assessment := snapshot.assessmentFor root
    let uses := (jsonArrayField? assessment.details "uses").getD #[]
    unless uses.size == 2 &&
        uses.any (fun row => jsonBoolField? row "defaultVisible" == some true &&
          ((jsonField? row "selection").bind (jsonField? · "ok")).isSome) &&
        uses.any (fun row => jsonBoolField? row "defaultVisible" == some false &&
          ((jsonField? row "selection").bind (jsonField? · "error")).isSome) do
      throwError "Expected complete visible and failing hidden uses in the full assessment"
    let occurrence : PreviewManifest.NodeOccurrenceMetadata := {
      label := root, title := "Off-site visibility", statementUses := Graph.capturedUses snapshot root `statement }
    let manifest : ManifestFile := { nodes := #[{ label := root, bodyless := some occurrence, assessment := some assessment }] }
    let .ok frontier := executeQuery manifest ["frontier", "visible_offsite_with_named_use"]
      | throwError "Could not query the off-site frontier"
    let .ok backlog := executeQuery manifest ["prose-backlog"]
      | throwError "Could not query the off-site backlog"
    unless (jsonArrayField? frontier "unresolvedPrerequisites").any (fun rows => rows.size == 1 &&
        rows.any (fun row => jsonStringField? row "reason" == some "off-site-complete")) &&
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
    let report := Report.ofNode (← registry candidate) node
    expect "Every formalization in the CLI control reports complete target coverage"
      (report.translations.size == candidate.translations.size && report.translations.all (·.result.complete))
    expect "Only the exact translation with a required review or attached claim has a contract"
      ((report.translations.filter (·.hasCorrespondenceContract)).map (·.value.key) == contracted)
    let occurrence : Informal.PreviewManifest.NodeOccurrenceMetadata := {
      label := node, title := "Coverage and correspondence" }
    let row : Informal.PreviewManifest.NodeRow := {
      label := node, bodyless := some occurrence
      assessment := some { details := Json.mkObj [("assessment", toJson report)] } }
    let manifest : ManifestFile := { nodes := #[row] }
    let compact := VersoBlueprint.Vbp.Internal.nodeCompactJson manifest row occurrence none
    let correspondence := jsonField? compact "status" >>= (jsonField? · "proseCorrespondence")
    expect "Only semantic prose with an explicit contract counts as verified correspondence"
      (let correspondenceCount := if verified then 1 else 0
       (correspondence >>= (jsonBoolField? · "hasVerifiedCorrespondence")) == some verified &&
         (correspondence >>= (jsonArrayField? · "translations")).any (·.size == correspondenceCount) &&
         (correspondence >>= (jsonArrayField? · "otherTranslations")).any
           (·.size == candidate.translations.size - correspondenceCount))
  let editedReport := Report.ofNode (← registry reviewedAfterEdit) node
  expect "Editing prose stales a relation-owned correspondence review"
    ((editedReport.translations.filter (·.hasCorrespondenceContract)).map (·.value.key) == #[relation] &&
      editedReport.translations.all (! ·.result.complete))
  let editedOccurrence : Informal.PreviewManifest.NodeOccurrenceMetadata := {
    label := node, title := "Coverage and correspondence" }
  let editedRow : Informal.PreviewManifest.NodeRow := {
    label := node, bodyless := some editedOccurrence
    assessment := some { details := Json.mkObj [("assessment", toJson editedReport)] } }
  let editedCompact := VersoBlueprint.Vbp.Internal.nodeCompactJson { nodes := #[editedRow] } editedRow editedOccurrence none
  let editedCorrespondence := jsonField? editedCompact "status" >>= (jsonField? · "proseCorrespondence")
  expect "Edited prose drops verified correspondence on a relation-owned review"
    ((editedCorrespondence >>= (jsonBoolField? · "hasVerifiedCorrespondence")) == some false &&
      (editedCorrespondence >>= (jsonArrayField? · "translations")).any (·.size == 1))

-- Regression for on-site cross-package and consumer-prose `missing-native-contract`
-- selection failures (GRH `astra-033` silent-green hazard):
-- (1) `one_lift_height` (origin `GRH`) selects on-site complete `height_le` (origin `TauCeti`)
--     under `effectiveTargetOrigin = GRH` -> `missing-native-contract` on ordinary native selection.
-- (2) `public_rh` depends on `one_lift_height` (transitively blocked).
-- (3) `complete_with_prose_err` is Lean-complete (`byState = complete`) but carries a failing
--     consumer-prose selection (`GRHBlueprint` -> `height_le` with `missing-native-contract`).
-- (4) Control: `lean_uses_prose` depends on on-site `prose_prereq` (`prose-only`) with
--     `missing-native-contract` -> keeps `formalize-prose`, must NOT emit `resolve-failed-selection`.
private def failedSelectionVisibilityManifest : ManifestFile :=
  let leanCtx (proj : Name) : Informal.Realizations.Context := { system := some `lean, project := proj }
  let proseCtx (proj : Name) : Informal.Realizations.Context := { system := none, project := proj }
  let mkLeanReal (node origin role : Name) (status : String) : Json :=
    let model : Informal.Realizations.Realization := {
      key := ⟨node, origin, `lean, role⟩, context := leanCtx origin
    }
    Json.mkObj [
      ("value", toJson model),
      ("result", Json.mkObj [("status", Json.str status), ("localComplete", Json.bool true)]),
      ("declarations", Json.arr #[]),
      ("ordinaryNative", Json.bool true)
    ]
  let mkProseReal (node origin : Name) : Json :=
    let model : Informal.Realizations.Realization := {
      key := ⟨node, origin, `verso, `statement⟩, context := proseCtx origin
    }
    Json.mkObj [
      ("value", toJson model),
      ("result", Json.mkObj [("status", Json.str "unassessed"), ("localComplete", Json.bool false)]),
      ("declarations", Json.arr #[]),
      ("ordinaryNative", Json.bool false),
      ("documents", Json.arr #[reportedDocumentJson `verso])
    ]
  let mkFailedUse (src target : Name) (srcOrigin effTargetOrigin : Name)
      (ctx : Informal.Realizations.Context) (axis : Name) (selectedNative : Bool)
      (code : String) : Json :=
    let owner : Informal.Realizations.UseOwner :=
      if selectedNative then .realization srcOrigin `lean (some axis)
      else .realization srcOrigin `verso (some `statement)
    Json.mkObj [
      ("source", toJson src),
      ("sourceOrigin", toJson srcOrigin),
      ("sourceContext", toJson ctx),
      ("effectiveTargetOrigin", toJson effTargetOrigin),
      ("owner", toJson owner),
      ("axis", toJson axis),
      ("reference", toJson ({ label := target } : Informal.Data.UseRef)),
      ("selection", Json.mkObj [
        ("error", Json.mkObj [
          ("code", Json.str code),
          ("subject", toJson target),
          ("message", Json.str s!"{code} for {target}")
        ])
      ]),
      ("defaultVisible", Json.bool true),
      ("selectedByOrdinaryNative", Json.bool selectedNative),
      ("selectionComplete", Json.null),
      ("unfinishedRequirements", Json.arr #[])
    ]
  let mkAssessment (hasNative stmtOk bodyOk reqOk stmtDepsOk proofDepsOk : Bool)
      (selectedLeanUseCount : Nat) (reals uses : Array Json) : Informal.Realizations.NodeAssessment := {
    hasNativeDeclarations := hasNative
    nativeStatementComplete := stmtOk
    hasNativeBodyRequirement := hasNative
    nativeBodyComplete := bodyOk
    proofRoleComplete := if hasNative then some bodyOk else none
    requiredComplete := reqOk
    selectedLeanUseCount
    statementDependenciesComplete := stmtDepsOk
    proofDependenciesComplete := proofDepsOk
    details := Json.mkObj [
      ("assessment", Json.mkObj [
        ("realizations", Json.arr reals),
        ("translations", Json.arr #[]),
        ("requirements", Json.arr #[]),
        ("evidence", Json.arr #[])
      ]),
      ("nativeLocalSummary", Json.mkObj [("ordinaryNativeRequirements", Json.arr #[])]),
      ("uses", Json.arr uses),
      ("sourceDiagnostics", Json.arr #[])
    ]
  }
  let lHeight := label "height_le"
  let lLift := label "one_lift_height"
  let lPublic := label "public_rh"
  let lCompleteProseErr := label "complete_with_prose_err"
  let lProsePrereq := label "prose_prereq"
  let lLeanUsesProse := label "lean_uses_prose"
  let lDualOffsiteErr := label "dual_axis_offsite_err"
  let lOffsiteDualTarget := label "offsite_dual_fail"
  let assessmentFor (name : Name) : Option Informal.Realizations.NodeAssessment :=
    if name == lHeight then
      some <| mkAssessment true true true true true true 0
        #[mkLeanReal lHeight `TauCeti `statement "complete", mkLeanReal lHeight `TauCeti `proof "complete"] #[]
    else if name == lLift then
      some <| mkAssessment true true true false false false 1
        #[mkLeanReal lLift `GRH `statement "blocked", mkLeanReal lLift `GRH `proof "blocked"]
        #[mkFailedUse lLift lHeight `GRH `GRH (leanCtx `GRH) `statement true "missing-native-contract",
          mkFailedUse lLift lHeight `GRHBlueprint `GRHBlueprint (proseCtx `GRHBlueprint) `statement false "missing-native-contract"]
    else if name == lPublic then
      some <| mkAssessment true true true false false false 1
        #[mkLeanReal lPublic `GRH `statement "blocked", mkLeanReal lPublic `GRH `proof "blocked"] #[]
    else if name == lCompleteProseErr then
      some <| mkAssessment true true true true true true 0
        #[mkLeanReal lCompleteProseErr `GRH `statement "complete",
          mkLeanReal lCompleteProseErr `GRH `proof "complete",
          mkProseReal lCompleteProseErr `GRHBlueprint]
        #[mkFailedUse lCompleteProseErr lHeight `GRHBlueprint `GRHBlueprint (proseCtx `GRHBlueprint) `statement false "missing-native-contract"]
    else if name == lProsePrereq then
      some <| mkAssessment false false false false true true 0
        #[mkProseReal lProsePrereq `GRHBlueprint] #[]
    else if name == lLeanUsesProse then
      some <| mkAssessment true true true false false false 1
        #[mkLeanReal lLeanUsesProse `GRH `statement "blocked", mkLeanReal lLeanUsesProse `GRH `proof "blocked"]
        #[mkFailedUse lLeanUsesProse lProsePrereq `GRH `GRH (leanCtx `GRH) `statement true "missing-native-contract"]
    else if name == lDualOffsiteErr then
      some <| mkAssessment true true true false false false 2
        #[mkLeanReal lDualOffsiteErr `GRH `statement "blocked", mkLeanReal lDualOffsiteErr `GRH `proof "blocked"]
        #[mkFailedUse lDualOffsiteErr lOffsiteDualTarget `GRH `GRH (leanCtx `GRH) `statement true "missing-target",
          mkFailedUse lDualOffsiteErr lOffsiteDualTarget `GRH `GRH (leanCtx `GRH) `proof true "missing-native-contract"]
    else none
  withNodeRows {
    previews := #[
      { key := "informal:height_le:statement", targetKind := .block, label := lHeight,
        facet := .statement, kind := some .lemma, title := "Height bound in TauCeti" },
      { key := "informal:one_lift_height:statement", targetKind := .block, label := lLift,
        facet := .statement, kind := some .theorem, title := "Cross-package lift height",
        statementUses := #[{ label := lHeight }] },
      { key := "informal:public_rh:statement", targetKind := .block, label := lPublic,
        facet := .statement, kind := some .theorem, title := "Public RH downstream",
        statementUses := #[{ label := lLift }] },
      { key := "informal:complete_with_prose_err:statement", targetKind := .block, label := lCompleteProseErr,
        facet := .statement, kind := some .lemma, title := "Lean-complete with prose selection failure",
        statementUses := #[{ label := lHeight }] },
      { key := "informal:prose_prereq:statement", targetKind := .block, label := lProsePrereq,
        facet := .statement, kind := some .lemma, title := "Prose-only prerequisite" },
      { key := "informal:lean_uses_prose:statement", targetKind := .block, label := lLeanUsesProse,
        facet := .statement, kind := some .theorem, title := "Lean node using prose-only prereq",
        statementUses := #[{ label := lProsePrereq }] },
      { key := "informal:dual_axis_offsite_err:statement", targetKind := .block, label := lDualOffsiteErr,
        facet := .statement, kind := some .theorem, title := "Dual-axis off-site mixed selection failure",
        statementUses := #[{ label := lOffsiteDualTarget }],
        proofUses := #[{ label := lOffsiteDualTarget }] }
    ]
  } assessmentFor

#eval show IO Unit from do
  let .ok stats := executeQuery failedSelectionVisibilityManifest ["stats"]
    | throw <| IO.userError "Failed to query stats on failedSelectionVisibilityManifest"
  let .ok fLift := executeQuery failedSelectionVisibilityManifest ["frontier", "one_lift_height"]
    | throw <| IO.userError "Failed to query frontier one_lift_height"
  let .ok fPublic := executeQuery failedSelectionVisibilityManifest ["frontier", "public_rh"]
    | throw <| IO.userError "Failed to query frontier public_rh"
  let .ok fProseCtl := executeQuery failedSelectionVisibilityManifest ["frontier", "lean_uses_prose"]
    | throw <| IO.userError "Failed to query frontier lean_uses_prose"
  let .ok fDualOff := executeQuery failedSelectionVisibilityManifest ["frontier", "dual_axis_offsite_err"]
    | throw <| IO.userError "Failed to query frontier dual_axis_offsite_err"
  -- Stats must expose all 6 failed selections (4 native + 2 prose) by count and code,
  -- even though `actionableCount == 0` and only the 1 off-site edge is in `unresolvedReferenceCount`.
  unless jsonNatField? stats "actionableCount" == some 0 &&
      jsonNatField? stats "unresolvedReferenceCount" == some 1 &&
      jsonNatField? stats "failedSelectionCount" == some 6 &&
      jsonNatField? stats "failedNativeSelectionCount" == some 4 &&
      (jsonField? stats "failedSelectionsByCode" >>= (jsonNatField? · "missing-native-contract")) == some 5 &&
      (jsonField? stats "failedSelectionsByCode" >>= (jsonNatField? · "missing-target")) == some 1 do
    throw <| IO.userError s!"Stats failed to surface selection errors: {stats.compress}"
  -- Direct frontier on `one_lift_height` emits `resolve-failed-selection` with origin context.
  unless (jsonArrayField? fLift "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a =>
        jsonStringField? a "kind" == some "resolve-failed-selection" &&
        jsonStringField? a "label" == some "one_lift_height" &&
        jsonStringField? a "targetLabel" == some "height_le" &&
        jsonStringField? a "axis" == some "statement" &&
        jsonStringField? a "diagnosticCode" == some "missing-native-contract" &&
        jsonStringField? a "sourceOrigin" == some "GRH" &&
        jsonStringField? a "effectiveTargetOrigin" == some "GRH" &&
        (jsonArrayField? a "path").any (·.isEmpty))) do
    throw <| IO.userError s!"Direct frontier missed resolve-failed-selection: {fLift.compress}"
  -- Transitive frontier on `public_rh` surfaces `resolve-failed-selection` from blocked ancestor `one_lift_height`.
  unless (jsonArrayField? fPublic "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a =>
        jsonStringField? a "kind" == some "resolve-failed-selection" &&
        jsonStringField? a "label" == some "one_lift_height" &&
        jsonStringField? a "targetLabel" == some "height_le" &&
        (jsonArrayField? a "path").any (·.size == 1))) do
    throw <| IO.userError s!"Transitive frontier missed ancestor resolve-failed-selection: {fPublic.compress}"
  -- Control: on-site prose-only prerequisite keeps `formalize-prose` without duplicate `resolve-failed-selection`.
  unless (jsonArrayField? fProseCtl "nextActions").any (fun actions =>
      actions.size == 1 &&
      (actions[0]?).any (fun a =>
        jsonStringField? a "kind" == some "formalize-prose" &&
        jsonStringField? a "label" == some "prose_prereq")) do
    throw <| IO.userError s!"Prose-only control emitted unexpected actions: {fProseCtl.compress}"
  -- Dual-axis off-site failure on same target: `statement` (`missing-target`) is explained
  -- by `resolve-missing-target`, while `proof` (`missing-native-contract`) still emits `resolve-failed-selection`.
  unless (jsonArrayField? fDualOff "nextActions").any (fun actions =>
      actions.size == 2 &&
      actions.any (fun a =>
        jsonStringField? a "kind" == some "resolve-missing-target" &&
        jsonStringField? a "label" == some "offsite_dual_fail") &&
      actions.any (fun a =>
        jsonStringField? a "kind" == some "resolve-failed-selection" &&
        jsonStringField? a "label" == some "dual_axis_offsite_err" &&
        jsonStringField? a "targetLabel" == some "offsite_dual_fail" &&
        jsonStringField? a "axis" == some "proof" &&
        jsonStringField? a "diagnosticCode" == some "missing-native-contract")) do
    throw <| IO.userError s!"Dual-axis off-site failure suppressed unexplained axis: {fDualOff.compress}"
  -- `vbp query diagnostics` exposes the full site-wide inventory of failed selections and
  -- source diagnostics in one call, agreeing with `stats` counters and `explainedBy` classifications.
  let .ok cleanDiag := executeQuery sampleManifest ["diagnostics"]
    | throw <| IO.userError "Failed to query diagnostics on sampleManifest"
  unless jsonNatField? cleanDiag "failedSelectionCount" == some 0 &&
      jsonNatField? cleanDiag "failedNativeSelectionCount" == some 0 &&
      jsonNatField? cleanDiag "unexplainedFailedSelectionCount" == some 0 &&
      jsonNatField? cleanDiag "sourceDiagnosticCount" == some 0 &&
      (jsonArrayField? cleanDiag "failedSelections").any (·.isEmpty) &&
      (jsonArrayField? cleanDiag "sourceDiagnostics").any (·.isEmpty) do
    throw <| IO.userError s!"Clean manifest diagnostics should be empty: {cleanDiag.compress}"
  let lSrcDiag := label "node_with_source_diags"
  let lUncaptured := label "uncaptured_diag_node"
  let lHiddenDocBodyless := label "bodyless_hidden_docstring_err"
  let lHiddenMissingTarget := label "hidden_missing_offsite"
  let hiddenDocUse : Json := Json.mkObj [
    ("source", toJson lHiddenDocBodyless),
    ("sourceOrigin", toJson `GRHBlueprint),
    ("sourceContext", toJson ({ system := none, project := `GRHBlueprint } : Informal.Realizations.Context)),
    ("effectiveTargetOrigin", toJson `GRHBlueprint),
    ("owner", toJson (Informal.Realizations.UseOwner.realization `GRHBlueprint `docstring (some `statement))),
    ("axis", toJson `statement),
    ("reference", toJson ({ label := lHiddenMissingTarget } : Informal.Data.UseRef)),
    ("selection", Json.mkObj [
      ("error", Json.mkObj [
        ("code", Json.str "missing-target"),
        ("subject", toJson lHiddenMissingTarget),
        ("message", Json.str "missing-target for hidden_missing_offsite")
      ])
    ]),
    ("defaultVisible", Json.bool false),
    ("selectedByOrdinaryNative", Json.bool false),
    ("selectionComplete", Json.null),
    ("unfinishedRequirements", Json.arr #[])
  ]
  let hiddenBodylessAssessment : Informal.Realizations.NodeAssessment := {
    hasNativeDeclarations := false
    nativeStatementComplete := false
    hasNativeBodyRequirement := false
    nativeBodyComplete := false
    proofRoleComplete := none
    requiredComplete := false
    selectedLeanUseCount := 0
    statementDependenciesComplete := true
    proofDependenciesComplete := true
    details := Json.mkObj [
      ("assessment", Json.mkObj [
        ("realizations", Json.arr #[]), ("translations", Json.arr #[]),
        ("requirements", Json.arr #[]), ("evidence", Json.arr #[])
      ]),
      ("nativeLocalSummary", Json.mkObj [("ordinaryNativeRequirements", Json.arr #[])]),
      ("uses", Json.arr #[hiddenDocUse]),
      ("sourceDiagnostics", Json.arr #[])
    ]
  }
  let srcDiagAssessment : Informal.Realizations.NodeAssessment := {
    hasNativeDeclarations := false
    nativeStatementComplete := false
    hasNativeBodyRequirement := false
    nativeBodyComplete := false
    proofRoleComplete := none
    requiredComplete := false
    selectedLeanUseCount := 0
    statementDependenciesComplete := true
    proofDependenciesComplete := true
    details := Json.mkObj [
      ("assessment", Json.mkObj [
        ("realizations", Json.arr #[]), ("translations", Json.arr #[]),
        ("requirements", Json.arr #[]), ("evidence", Json.arr #[])
      ]),
      ("nativeLocalSummary", Json.mkObj [("ordinaryNativeRequirements", Json.arr #[])]),
      ("uses", Json.arr #[]),
      ("sourceDiagnostics", Json.arr #[
        Json.mkObj [
          ("code", Json.str "source-association-unavailable"),
          ("subject", Json.str "doc:missing"),
          ("message", Json.str "source document missing")
        ],
        Json.mkObj [
          ("code", Json.str "invalid-adoption"),
          ("subject", Json.str "node_with_source_diags"),
          ("message", Json.str "docstring adoption invalid")
        ]
      ])
    ]
  }
  let diagManifest : ManifestFile := {
    failedSelectionVisibilityManifest with
    previews := failedSelectionVisibilityManifest.previews ++ #[
      { key := "informal:node_with_source_diags:statement", targetKind := .block, label := lSrcDiag,
        facet := .statement, kind := some .lemma, title := "Node with source diagnostics" },
      { key := "informal:uncaptured_diag_node:statement", targetKind := .block, label := lUncaptured,
        facet := .statement, kind := some .lemma, title := "Uncaptured node" }
    ]
    nodes := failedSelectionVisibilityManifest.nodes ++ #[
      { label := lSrcDiag, primaryKey := some "informal:node_with_source_diags:statement",
        assessment := some srcDiagAssessment },
      { label := lHiddenDocBodyless,
        bodyless := some {
          label := lHiddenDocBodyless, kind := some .lemma, title := "Bodyless named-docstring failure"
        },
        assessment := some hiddenBodylessAssessment },
      { label := lUncaptured, primaryKey := some "informal:uncaptured_diag_node:statement",
        assessment := none }
    ]
  }
  let .ok diagStats := executeQuery diagManifest ["stats"]
    | throw <| IO.userError "Failed to query stats on diagManifest"
  let .ok diag := executeQuery diagManifest ["diagnostics"]
    | throw <| IO.userError "Failed to query diagnostics on diagManifest"
  let .ok hiddenFrontier := executeQuery diagManifest ["frontier", "bodyless_hidden_docstring_err"]
    | throw <| IO.userError "Failed to query frontier on bodyless_hidden_docstring_err"
  let .ok diagBacklog := executeQuery diagManifest ["prose-backlog"]
    | throw <| IO.userError "Failed to query prose-backlog on diagManifest"
  unless jsonNatField? diagStats "sourceDiagnosticCount" == some 2 &&
      jsonNatField? diagStats "failedSelectionCount" == some 7 &&
      jsonNatField? diagStats "unresolvedReferenceCount" == some 1 &&
      jsonNatField? diagBacklog "unresolvedReferenceCount" == some 1 &&
      (jsonArrayField? hiddenFrontier "unresolvedPrerequisites").any (·.isEmpty) &&
      jsonNatField? diag "capturedNodeCount" == jsonNatField? diagStats "capturedNodeCount" &&
      jsonNatField? diag "uncapturedNodeCount" == some 1 &&
      jsonNatField? diag "failedSelectionCount" == jsonNatField? diagStats "failedSelectionCount" &&
      jsonNatField? diag "failedNativeSelectionCount" == jsonNatField? diagStats "failedNativeSelectionCount" &&
      jsonNatField? diag "unexplainedFailedSelectionCount" == some 5 &&
      jsonField? diag "failedSelectionsByCode" == jsonField? diagStats "failedSelectionsByCode" &&
      jsonNatField? diag "sourceDiagnosticCount" == some 2 &&
      (jsonField? diag "sourceDiagnosticsByCode" >>= (jsonNatField? · "source-association-unavailable")) == some 1 &&
      (jsonField? diag "sourceDiagnosticsByCode" >>= (jsonNatField? · "invalid-adoption")) == some 1 do
    throw <| IO.userError s!"Diagnostics summary mismatch: diag={diag.compress}\nstats={diagStats.compress}"
  unless (jsonArrayField? diag "failedSelections").any (fun rows =>
      rows.size == 7 &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "bodyless_hidden_docstring_err" &&
        jsonStringField? r "targetLabel" == some "hidden_missing_offsite" &&
        jsonStringField? r "code" == some "missing-target" &&
        jsonField? r "sourceLocation" == some .null &&
        jsonField? r "explainedBy" == some .null) &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "one_lift_height" &&
        jsonStringField? r "targetLabel" == some "height_le" &&
        jsonStringField? r "targetState" == some "complete" &&
        jsonBoolField? r "selectedByOrdinaryNative" == some true &&
        jsonField? r "explainedBy" == some .null) &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "complete_with_prose_err" &&
        jsonStringField? r "sourceState" == some "complete" &&
        jsonBoolField? r "selectedByOrdinaryNative" == some false &&
        jsonField? r "explainedBy" == some .null) &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "lean_uses_prose" &&
        jsonStringField? r "targetLabel" == some "prose_prereq" &&
        jsonStringField? r "targetState" == some "prose-only" &&
        jsonStringField? r "explainedBy" == some "prose-only-target") &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "dual_axis_offsite_err" &&
        jsonStringField? r "axis" == some "statement" &&
        jsonField? r "targetState" == some .null &&
        jsonStringField? r "explainedBy" == some "off-site-missing-target") &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "dual_axis_offsite_err" &&
        jsonStringField? r "axis" == some "proof" &&
        jsonField? r "explainedBy" == some .null)) do
    throw <| IO.userError s!"Diagnostics failedSelections rows unexpected: {diag.compress}"
  unless (jsonArrayField? diag "sourceDiagnostics").any (fun rows =>
      rows.size == 2 &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "node_with_source_diags" &&
        jsonStringField? r "code" == some "source-association-unavailable" &&
        jsonStringField? r "subject" == some "doc:missing" &&
        jsonStringField? r "message" == some "source document missing") &&
      rows.any (fun r =>
        jsonStringField? r "label" == some "node_with_source_diags" &&
        jsonStringField? r "code" == some "invalid-adoption")) do
    throw <| IO.userError s!"Diagnostics sourceDiagnostics rows unexpected: {diag.compress}"
  -- Regression: an on-site prose-only failed native selection WITHOUT a matching authored
  -- edge is NOT visible in `frontier.openProsePrerequisites`, so it must stay `explainedBy: null`
  -- in `diagnostics` and emit `resolve-failed-selection` in `frontier`.
  let edgelessProseManifest : ManifestFile := {
    diagManifest with
    previews := diagManifest.previews.map fun entry =>
      if entry.label == label "lean_uses_prose" then
        { entry with statementUses := #[] }
      else
        entry
  }
  let .ok edgelessDiag := executeQuery edgelessProseManifest ["diagnostics"]
    | throw <| IO.userError "Failed to query diagnostics on edgelessProseManifest"
  let .ok edgelessFrontier := executeQuery edgelessProseManifest ["frontier", "lean_uses_prose"]
    | throw <| IO.userError "Failed to query frontier on edgeless lean_uses_prose"
  unless jsonNatField? edgelessDiag "unexplainedFailedSelectionCount" == some 6 &&
      (jsonArrayField? edgelessDiag "failedSelections").any (fun rows =>
        rows.any fun r =>
          jsonStringField? r "label" == some "lean_uses_prose" &&
          jsonStringField? r "targetLabel" == some "prose_prereq" &&
          jsonField? r "explainedBy" == some .null) &&
      (jsonArrayField? edgelessFrontier "openProsePrerequisites").any (·.isEmpty) &&
      (jsonArrayField? edgelessFrontier "nextActions").any (fun actions =>
        actions.any fun a =>
          jsonStringField? a "kind" == some "resolve-failed-selection" &&
          jsonStringField? a "label" == some "lean_uses_prose" &&
          jsonStringField? a "targetLabel" == some "prose_prereq" &&
          jsonStringField? a "diagnosticCode" == some "missing-native-contract") do
    throw <| IO.userError
      s!"Edgeless prose-target failed selection mismatch: diag={edgelessDiag.compress}\nfrontier={edgelessFrontier.compress}"

-- Subcommand help consistency, `vbp serve` option parsing, and filtered `vbp query labels`.
#eval show IO Unit from do
  -- 1. Help text coverage for every subcommand.
  let mainHelp := VersoBlueprint.Vbp.Main.helpText
  let discoverHelp := VersoBlueprint.Vbp.Main.discoverHelpText
  let serveHelp := VersoBlueprint.Vbp.Main.serveHelpText
  let queryHelp := VersoBlueprint.Vbp.Main.queryHelpText
  let checkHelp := VersoBlueprint.Vbp.Main.checkHelpText
  unless mainHelp.contains "lake exe vbp serve [--site <dir>] [--port <n>]" &&
      mainHelp.contains "labels [--state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]" &&
      discoverHelp.contains "lake exe vbp discover" &&
      serveHelp.contains "lake exe vbp serve [--site <dir>] [--port <n>]" &&
      serveHelp.contains "--site <dir>" &&
      serveHelp.contains "--port <n>" &&
      queryHelp.contains "lake exe vbp query [--site <dir>] <selector>" &&
      queryHelp.contains "Query selectors:" &&
      queryHelp.contains "labels [--state <state>] [--owner <owner>] [--tag <tag>] [--kind <kind>]" &&
      checkHelp.contains "lake exe vbp check [--site <dir>]" &&
      checkHelp.contains "--site <dir>" do
    throw <| IO.userError "Subcommand help texts missing expected usage lines"
  -- 2. Subcommand help dispatch exits 0 with expected text; unknown `help <cmd>` exits 2.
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
  -- 3. `parseServeOptions` validation and missing-site failure path.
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
  -- 4. Filtered `vbp query labels` on `frontierRegressionManifest` (plus `kind := none` / `native-blocked`).
  let .ok allLabels := executeQuery frontierRegressionManifest ["labels"]
    | throw <| IO.userError "Failed unfiltered labels query"
  let .ok proseLabels := executeQuery frontierRegressionManifest ["labels", "--state", "prose-only"]
    | throw <| IO.userError "Failed --state prose-only query"
  let .ok completeLabels := executeQuery frontierRegressionManifest ["labels", "--state", "complete"]
    | throw <| IO.userError "Failed --state complete query"
  let .ok lcbLabels := executeQuery frontierRegressionManifest ["labels", "--state", "locally-complete-blocked"]
    | throw <| IO.userError "Failed --state locally-complete-blocked query"
  let .ok actionableLabels := executeQuery frontierRegressionManifest ["labels", "--state", "native-actionable"]
    | throw <| IO.userError "Failed --state native-actionable query"
  let .ok uncapturedLabels := executeQuery frontierRegressionManifest ["labels", "--state", "uncaptured"]
    | throw <| IO.userError "Failed --state uncaptured query"
  let .ok aliceByDisplay := executeQuery frontierRegressionManifest ["labels", "--owner", "Alice"]
    | throw <| IO.userError "Failed --owner Alice query"
  let .ok aliceByLabel := executeQuery frontierRegressionManifest ["labels", "--owner", "alice"]
    | throw <| IO.userError "Failed --owner alice query"
  let .ok multiTag := executeQuery frontierRegressionManifest ["labels", "--tag", "nat-add", "--tag", "compiler"]
    | throw <| IO.userError "Failed repeated --tag query"
  let .ok multiTagEmpty := executeQuery frontierRegressionManifest ["labels", "--tag", "nat-add", "--tag", "missing-tag"]
    | throw <| IO.userError "Failed empty repeated --tag query"
  let .ok lemmaKind := executeQuery frontierRegressionManifest ["labels", "--kind", "Lemma"]
    | throw <| IO.userError "Failed case-insensitive --kind Lemma query"
  let .ok combined := executeQuery frontierRegressionManifest
      ["labels", "--state", "prose-only", "--owner", "Alice", "--tag", "compiler", "--kind", "theorem"]
    | throw <| IO.userError "Failed combined labels filter query"
  let .ok nativeBlockedLabels := executeQuery failedSelectionVisibilityManifest ["labels", "--state", "native-blocked"]
    | throw <| IO.userError "Failed --state native-blocked query"
  let unknownKindManifest : ManifestFile := {
    frontierRegressionManifest with
    nodes := frontierRegressionManifest.nodes.push {
      label := label "bodyless_unknown_kind"
      bodyless := some { label := label "bodyless_unknown_kind", kind := none, title := "No kind" }
      assessment := none
    }
  }
  let .ok unknownKindLabels := executeQuery unknownKindManifest ["labels", "--kind", "unknown"]
    | throw <| IO.userError "Failed --kind unknown query"
  let labelNames (json : Json) : Array String :=
    ((jsonArrayField? json "labels").getD #[]).filterMap (jsonStringField? · "label")
  unless (labelNames allLabels).size > (labelNames proseLabels).size &&
      (labelNames proseLabels).contains "nat_add_compiler_preservation" &&
      (labelNames proseLabels).contains "nat_add_supported_lowering" &&
      !(labelNames proseLabels).contains "nat_add_preservation_of_lowering" &&
      labelNames completeLabels == #["nat_add_preservation_of_lowering"] &&
      (labelNames lcbLabels).contains "validated_return" &&
      (labelNames lcbLabels).contains "admission_closure" &&
      (labelNames actionableLabels).contains "external_spec" &&
      (labelNames uncapturedLabels).contains "uncaptured_node" &&
      labelNames aliceByDisplay == #["nat_add_compiler_preservation"] &&
      labelNames aliceByLabel == #["nat_add_compiler_preservation"] &&
      labelNames multiTag == #["nat_add_compiler_preservation"] &&
      (labelNames multiTagEmpty).isEmpty &&
      (labelNames lemmaKind).contains "nat_add_supported_lowering" &&
      !(labelNames lemmaKind).contains "nat_add_compiler_preservation" &&
      labelNames combined == #["nat_add_compiler_preservation"] &&
      (labelNames nativeBlockedLabels).isEmpty ==
        (failedSelectionVisibilityManifest.nodes.all fun r =>
          VersoBlueprint.Vbp.Internal.nodeAssessmentState r.assessment != "native-blocked") &&
      (labelNames unknownKindLabels).contains "bodyless_unknown_kind" do
    throw <| IO.userError s!"Filtered labels query mismatch: prose={labelNames proseLabels}, complete={labelNames completeLabels}, alice={labelNames aliceByDisplay}, combined={labelNames combined}, unknownKind={labelNames unknownKindLabels}"
  -- 5. Invalid `labels` filters fail during `parseQueryPlan` before reading manifest.
  for badLabels in [
    ["labels", "--state"],
    ["labels", "--state", "bogus"],
    ["labels", "--state", "complete", "--state", "prose-only"],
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
  -- 6. `--site` cannot hide a missing label-filter value; valid `--site` placements still work.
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
    ["query", "labels", "--state", "--site", "_out/does-not-exist-vbp-test", "complete"],
    ["query", "labels", "--owner", "--site", "_out/does-not-exist-vbp-test", "Alice"],
    ["query", "labels", "--tag", "--site", "_out/does-not-exist-vbp-test", "nat-add"]
  ] do
    let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main malformedQueryWithSite)
    unless code == 2 && out.contains "got option '--site'" do
      throw <| IO.userError
        s!"Expected exit 2 rejecting --site as filter value for {malformedQueryWithSite}, got code={code}, out={out}"
  -- 7. Top-level query selector typo hints & selector value-option single source of truth.
  for sel in ["stats", "diagnostics", "prose-backlog", "selectors"] do
    let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main [sel])
    let hint := s!"did you mean 'lake exe vbp query {sel}'?"
    unless code == 2 && out.contains hint do
      throw <| IO.userError s!"Expected exit 2 with '{hint}' for `{sel}`, got code={code}, out={out}"
  let (bogusOut, bogusCode) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main ["bogus-cmd"])
  unless bogusCode == 2 && bogusOut.contains "unknown command 'bogus-cmd'" && !bogusOut.contains "did you mean" do
    throw <| IO.userError s!"Unexpected output for bogus-cmd: code={bogusCode}, out={bogusOut}"
  unless VersoBlueprint.Vbp.querySelectorValueOptions "labels" == ["--state", "--owner", "--tag", "--kind"] &&
      (VersoBlueprint.Vbp.querySelectorValueOptions "stats").isEmpty do
    throw <| IO.userError "Unexpected querySelectorValueOptions metadata"

end Verso.VersoBlueprintTests.Vbp
