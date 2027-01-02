import VersoBlueprint.Attribute
import VersoBlueprint.Informal.Code
import VersoBlueprint.Realizations.Authoring
import VersoBlueprint.Vbp
import VersoBlueprint.VbpMain
import VersoBlueprintTests.BlueprintRealizations
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.FrontierFixture

namespace Verso.VersoBlueprintTests.Vbp

open Lean
open Informal.Graph

abbrev ManifestFile := Informal.PreviewManifest.File
abbrev HtmlCacheFile := Informal.PreviewManifest.HtmlCache.File
abbrev RelatedEntry := Informal.PreviewManifest.RelatedEntry

private def executeQueryResult (manifest : ManifestFile) (args : List String) :
    Except String (Except VersoBlueprint.Vbp.MissingLabel Json) :=
  match VersoBlueprint.Vbp.parseQueryPlan args with
  | .ok none => .ok (.ok VersoBlueprint.Vbp.querySelectorsJson)
  | .ok (some plan) => (plan.run (m := Except IO.Error) manifest.index).mapError toString
  | .error err => .error err

/-- Run a query as the CLI does, reading the document texts it needs from `site`. -/
private def executeSiteQueryResult (site : System.FilePath) (manifest : ManifestFile) (args : List String) :
    IO (Except String (Except VersoBlueprint.Vbp.MissingLabel Json)) := do
  match VersoBlueprint.Vbp.parseQueryPlan args with
  | .ok none => return .ok (.ok VersoBlueprint.Vbp.querySelectorsJson)
  | .ok (some plan) =>
    let dataDir ← VersoBlueprint.Vbp.dataDirForSite site
    return .ok (← plan.run manifest.index (Informal.RealizationDocuments.readTexts dataDir))
  | .error err => return .error err

private def executeQuery (manifest : ManifestFile) (args : List String) : Except String Json :=
  match executeQueryResult manifest args with
  | .ok (.ok json) => .ok json
  | .ok (.error missing) => .error s!"unknown-label:{missing.label}"
  | .error err => .error err

private def label (value : String) : Name :=
  Name.mkSimple value

private def statementEdge (source target : Name) : Informal.Frontier.UseEdge :=
  fixtureUseEdge source `statement target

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
  frontier := fixtureSnapshot { uses := #[statementEdge `addition_assoc `addition_spec] }
  previews := #[
    {
      key := "informal:addition_spec:statement"
      targetKind := .block
      defaultPreview := true
      label := label "addition_spec"
      facet := .statement
      kind := some .definition
      title := "Definition 1"
      tags := #["starter"]
    },
    {
      key := "informal:addition_assoc:statement"
      targetKind := .block
      defaultPreview := true
      label := label "addition_assoc"
      facet := .statement
      kind := some .theorem
      title := "Theorem 2"
      statementUses := #[{ label := label "addition_spec" }]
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
  frontier := fixtureSnapshot { uses := sampleManifest.frontier.uses.push (statementEdge `external_bodyless `addition_spec) }
  previews := sampleManifest.previews.push {
    key := Informal.PreviewKey.externalMarkup (label "external_bodyless")
    targetKind := .externalMarkup
    label := label "external_bodyless"
    facet := .statement
    kind := some .corollary
    title := "Corollary 3"
    statementUses := #[{ label := label "addition_spec" }]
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
  frontier := fixtureSnapshot { uses := #[statementEdge `relation_source `relation_target] }
  previews := #[
    {
      key := "informal:relation_source:statement"
      targetKind := .block
      defaultPreview := true
      label := label "relation_source"
      facet := .statement
      kind := some .theorem
      title := "Theorem 1"
    }
  ]
}

private def sampleUnfinalizedReferenceManifest : ManifestFile := withNodeRows {
  previews := #[
    {
      key := "informal:reference_source:statement"
      targetKind := .block
      defaultPreview := true
      label := label "reference_source"
      facet := .statement
      kind := some .theorem
      title := "Reference source"
      parent := some (label "reference_group")
      leanCodePreviewKeys := #[
        "lean:Valid",
        "lean:MissingManifest",
        "lean:MissingCache"
      ]
    },
    {
      key := "informal:valid_target:statement"
      targetKind := .block
      defaultPreview := true
      label := label "valid_target"
      facet := .statement
      kind := some .definition
      title := "Valid target"
      parent := some `reference_group
    },
    {
      key := "informal:missing_cache_target:statement"
      targetKind := .block
      defaultPreview := true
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
  }]
  frontier := fixtureSnapshot { uses := #[
    statementEdge `reference_source `valid_target, statementEdge `valid_target `reference_source,
    statementEdge `reference_source `cache_only_target, statementEdge `reference_source `markup_target,
    statementEdge `bodyless_node `reference_source] }
}

private def sampleUnfinalizedReferenceCache : HtmlCacheFile := {
  entries := #[
    { key := "informal:reference_source:statement", html := "<div>reference source</div>" },
    { key := "informal:valid_target:statement", html := "<div>valid target</div>" },
    { key := "informal:cache_only_target:statement", html := "<div>cache only target</div>" },
    { key := "lean:Valid", html := "<pre>Valid</pre>" }
  ]
}

private def finishNative (node role : Name) : Informal.Frontier.ActionRow :=
  let realization : Informal.Realizations.RealizationKey := ⟨node, `blueprintFixtures, `lean, role⟩
  let object : Informal.Realizations.ObjectKey := ⟨⟨some `lean, `blueprintFixtures⟩, "testDeclaration"⟩
  { action := .finishNative (.named (.declaration realization object) role), anchors := #[realization] }

private def sampleMetadataManifest : ManifestFile := withNodeRows {
  tags := #[{ id := "alpha" }, { id := "beta" }, { id := "zeta" }]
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
  frontier := fixtureSnapshot { actions := #[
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
      (expectedMark : Informal.StatusKeyEntry)
      (kind : Informal.Data.NodeKind := .theorem) : Bool :=
    let statementSource : Informal.BlockCodeData := { externalDecls := #[
      (Informal.Data.ExternalRef.ofName `truthDecl).mapBinding fun b => { b with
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
           | some mark => mark.status == expectedMark &&
               mark.title.contains assessment.leanRequirementMessage
           | none => false),
          jsonArrayHasStringField rows "facet" "statement",
          jsonArrayHasStringField rows "facet" "proof"]
        checks.all id
      | _, _ => false
  check { statement := some .complete, proof := some .waiting } .requirementsOpen &&
    check { statement := some .complete, proof := some .unfinished } .warning &&
    check { proof := some .complete } .proved &&
    check { statement := some .complete, proof := some .complete } .proved &&
    check { statement := some .complete, implementation := some .waiting } .requirementsOpen .definition &&
    (match executeQuery sampleManifest ["status", "addition_assoc"] with
     | .ok json =>
         match jsonField? json "validation" with
         | some validation => jsonStringField? json "asOf" == some "uncaptured" &&
             jsonBoolField? validation "captured" == some false
         | none => false
     | .error _ => false)

section WhyNotComplete

/-- A Lean proof whose own check passes but waits on another node's unfinished proof. -/
private def waitingFrontier : Informal.Frontier.Work :=
  let proof : Informal.Realizations.RealizationKey := ⟨`addition_assoc, `P, `lean, `proof⟩
  let spec := { proof with node := `addition_spec }
  let check (key : Informal.Realizations.RealizationKey) (decl : String) : Informal.Realizations.RequirementKey :=
    .named (.declaration key ⟨.forSystem `lean `P, decl⟩) `proof
  let own := check proof "assoc"
  let other := check spec "spec"
  { realizations := #[{ key := proof, system := some `lean, project := "P", standing := .waiting, required := #[own] }]
    requirements := #[
      { key := own, contract := .check "lean", status := .blocked, localStatus := .complete
        prerequisites := #[other], blockedBy := #[other] },
      { key := other, contract := .check "lean", status := .pending, localStatus := .pending
        prerequisites := #[], issues := #[{ code := "check-not-passed", message := "Lean found sorry in its proof." }] }] }

-- `why-not-complete` follows what a requirement waits on to where it ends, and starts there.
/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let manifest := { sampleManifest with frontier := fixtureSnapshot waitingFrontier }

    match executeQuery manifest ["why-not-complete", "addition_assoc"] with
    | .ok json =>
      match (json.getObjValAs? (Array Json) "explanations").toOption with
      | some #[explanation] =>
        (explanation.getObjValAs? String "subject").toOption == some "lean.proof" &&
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
      text.contains "lake exe vbp build [--site <name>] [--output <dir>] [--pdf] [--verbose]" &&
      text.contains "--pdf builds _out/site/pdf/main.pdf" &&
      text.contains "--verbose shows Blueprint generation phase progress during build" &&
      text.contains "--serve --port <n>" &&
      text.contains "writes _out/site" &&
      !text.contains "lake exe vbp query [--site <dir>] node <label>"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let text := VersoBlueprint.Vbp.Main.buildHelpText
    text.contains "lake exe vbp build [--site <name>] [--output <dir>] [--pdf] [--verbose]" &&
      text.contains "--site <name>" &&
      text.contains "--verbose" &&
      text.contains "Show Blueprint generation phase progress" &&
      text.contains "--port <n>"

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    VersoBlueprint.Vbp.Main.siteBuildArgs "_out/site" false ==
      #["--output", "_out/site"] &&
    VersoBlueprint.Vbp.Main.siteBuildArgs "_out/site" true ==
      #["--output", "_out/site", "--verbose"] &&
    VersoBlueprint.Vbp.Main.siteWrapperSource `ProjectTemplate.Site (some `ProjectTemplate.site) "src dir/inputs.json"
        #["--output", "_out/site"] ==
      "import VersoBlueprint.SiteBuild\nimport ProjectTemplate.Site\n#blueprint_build ProjectTemplate.site (sources := \"src dir/inputs.json\") \"--output\" \"_out/site\"\n" &&
    VersoBlueprint.Vbp.Main.siteWrapperSource `ProjectTemplate.Blueprint none "src dir/inputs.json"
        #["--output", "_out/site"] ==
      "import VersoBlueprint.SiteBuild\nimport ProjectTemplate.Blueprint\n#blueprint_build default ProjectTemplate.Blueprint (sources := \"src dir/inputs.json\") \"--output\" \"_out/site\"\n" &&
    -- `#blueprint_build default` must keep `default` non-reserved for importers.
    (default : Nat) == 0 &&
    (match VersoBlueprint.Vbp.Main.parseBuildOptions ["--site", "ProjectTemplate", "--output", "_out/custom"] {} with
      | .ok opts => opts.site? == some "ProjectTemplate" && opts.output.toString == "_out/custom"
      | .error _ => false) &&
    (match VersoBlueprint.Vbp.Main.parseBuildOptions ["--site"] {} with
      | .error msg => msg.contains "missing value after --site"
      | .ok _ => false) &&
    (match VersoBlueprint.Vbp.Main.parseBuildOptions ["--site", "--verbose"] {} with
      | .error msg => msg.contains "expected a site name after --site"
      | .ok _ => false)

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
            Informal.PreviewKey.externalMarkup (label "external_bodyless") &&
          externalEntry.isQueryableStatement && blockEntry.isQueryableStatement &&
          sampleMetadataManifest.index.ownerValues == #["Alpha", "Zed"] &&
          sampleMetadataManifest.index.tagValues == #["alpha", "beta", "zeta"] &&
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
      ({ actions } : Informal.Frontier.Work).actionableStageMap.get? node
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
    let count := (executeQuery fixture ["stats"]).toOption >>= (jsonField? · "ready") >>= (jsonNatField? · "nodes")
    queue fixture == queue duplicateResource &&
      duplicateResource.nodeEntries.size == fixture.nodeEntries.size &&
      entries.any (fun rows => rows.size == 2) && count == some 2

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    -- Strict resolution: a label outside the site and a semantic-only external-markup
    -- node have no preview; a dangling or non-code Lean key, or a site node whose
    -- preview has no body, is a generation error.
    let markupKey := "externalMarkup:markup_target"
    let markupEntry : Informal.PreviewManifest.Entry := {
      key := markupKey
      targetKind := .externalMarkup
      label := label "markup_target"
      facet := .statement
      kind := some .definition
      title := "Markup target"
      parent := some `reference_group
      defaultPreview := true
    }
    let finalizeWith (cache : HtmlCacheFile) (manifest : ManifestFile) :=
      manifest.finalizePreviewReferences
        (Informal.PreviewManifest.PreviewArtifactIndex.ofArtifacts manifest cache)
    let finalize := finalizeWith sampleUnfinalizedReferenceCache
    let fails (manifest : ManifestFile) (needle : String) :=
      match finalize manifest with
      | .error message => message.contains needle
      | .ok _ => false
    let source := sampleUnfinalizedReferenceManifest.previews[0]!
    let resolvableSource := { source with leanCodePreviewKeys := #["lean:Valid"] }
    let withSource (source : Informal.PreviewManifest.Entry) :=
      let previews := (sampleUnfinalizedReferenceManifest.previews.set! 0 source).filter
        (·.label != `missing_cache_target)
      let site := withNodeRows { sampleUnfinalizedReferenceManifest with previews := previews.push markupEntry }
      { site with nodes := site.nodes.push {
          label := `bodyless_node, assessment := none,
          bodyless := some { label := `bodyless_node, title := "Bodyless node" } } }
    let resolvedKeys (result : Except String ManifestFile) (markup : Option String) :=
      match result with
      | .ok finalized =>
        let index := finalized.index
        let panels := index.panels `reference_source
        let members := (panels.siblings? `reference_source).map (relatedPreviewKeys ·.entries)
        let valid := ("valid_target", some "informal:valid_target:statement")
        let semantic := ("markup_target", markup)
        relatedPreviewKeys panels.uses == #[valid, semantic, ("cache_only_target", none)] &&
          relatedPreviewKeys panels.usedBy == #[valid, ("bodyless_node", none)] &&
          members == some #[valid, semantic] &&
          relatedPreviewKeys (index.panels `bodyless_node).uses ==
            #[("reference_source", some "informal:reference_source:statement")]
      | .error _ => false
    let renderedMarkup := { sampleUnfinalizedReferenceCache with
      entries := sampleUnfinalizedReferenceCache.entries.push
        { key := markupKey, html := "<div>markup</div>" } }
    resolvedKeys (finalize (withSource resolvableSource)) none &&
      resolvedKeys (finalizeWith renderedMarkup (withSource resolvableSource)) (some markupKey) &&
      fails (withSource { resolvableSource with leanCodePreviewKeys := #["lean:Valid", "lean:MissingManifest"] })
        "lean:MissingManifest has no manifest entry" &&
      fails (withSource { resolvableSource with leanCodePreviewKeys := #["lean:MissingCache"] })
        "lean:MissingCache has no body" &&
      fails (withSource { resolvableSource with leanCodePreviewKeys := #["informal:valid_target:statement"] })
        "is not a Lean code preview" &&
      fails { sampleUnfinalizedReferenceManifest with
        previews := sampleUnfinalizedReferenceManifest.previews.set! 0 resolvableSource }
        "informal:missing_cache_target:statement has no body"

-- Serialized cache availability agrees with the browser's blank-body contract,
-- including Unicode whitespace.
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
    let manifest := { sampleUnfinalizedReferenceManifest with
      previews := sampleUnfinalizedReferenceManifest.previews.modify 0 fun source =>
        { source with leanCodePreviewKeys := #["lean:Valid"] } }
    let index := Informal.PreviewManifest.PreviewArtifactIndex.ofArtifacts manifest cache
    unless !index.resolves target do
      throw <| IO.userError "Blank cache body remained available"
    -- A site node whose only body is blank has no preview, so a reference to it fails.
    match manifest.finalizePreviewReferences index with
    | .error message =>
      unless message.contains s!"{target} has no body" do
        throw <| IO.userError s!"Unexpected reference error for a blank body: {message}"
    | .ok _ => throw <| IO.userError "Reference resolution accepted a blank body's preview key"
  for body in #["<span></span>", " body ", String.singleton (Char.ofNat 0x200B)] do
    unless (Informal.PreviewManifest.PreviewArtifactIndex.ofArtifacts sampleUnfinalizedReferenceManifest
        { entries := #[{ key := target, html := body }] }).resolves target do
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

private def writeRawManifestOnlySite (site : System.FilePath) (manifestJson : Json) : IO Unit := do
  let dataDir := site / "html-multi" / "-verso-data"
  IO.FS.createDirAll dataDir
  IO.FS.writeFile
    (dataDir / Informal.PreviewManifest.manifestFilename)
    manifestJson.compress

private def writeManifestOnlySite (site : System.FilePath) (manifest : ManifestFile) : IO Unit := do
  writeRawManifestOnlySite site (← IO.ofExcept manifest.encode)

private def queryExamples : List (String × List String) := [
  ("selectors", ["selectors"]),
  ("labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]", ["labels"]),
  ("node <label>", ["node", "addition_assoc"]),
  ("node-compact <label>", ["node-compact", "addition_assoc"]),
  ("status <label>", ["status", "addition_assoc"]),
  ("frontier <label> [--full]", ["frontier", "addition_assoc"]),
  ("outstanding [--offset <n>] [--limit <n>]", ["outstanding", "--limit", "3", "--offset", "0"]),
  ("realizations <label> [--full]", ["realizations", "addition_assoc"]),
  ("why-not-complete <label>", ["why-not-complete", "addition_assoc"]),
  ("uses <label>", ["uses", "addition_assoc"]),
  ("used-by <label>", ["used-by", "addition_assoc"]),
  ("group <label>", ["group", "addition_assoc"]),
  ("owners", ["owners"]),
  ("tags", ["tags"]),
  ("work-queue [--action <kind>] [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]", ["work-queue"]),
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
  show Bool from Id.run do
    let .ok json := sampleManifest.encode | return false
    return match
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
              jsonArrayContainsString selectors "work-queue [--action <kind>] [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]" &&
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
                let firstAction (entry : Json) := (jsonArrayField? entry "actions").bind (·[0]?)
                entries.size == 2 &&
                  jsonHasApiStability json &&
                  jsonStringField? statementEntry "statementStatus" == some "ready to formalize" &&
                  jsonStringField? statementEntry "proofStatus" == some "no proof status" &&
                  (firstAction statementEntry).any (fun action =>
                    jsonStringField? action "kind" == some "finish-native" &&
                    jsonStringField? action "stage" == some "statement" &&
                    (jsonField? action "requirement").isSome &&
                    (jsonField? action "realization").isSome &&
                    (jsonField? action "statementStatus").isNone &&
                    (jsonField? action "proofStatus").isNone) &&
                  (jsonField? statementEntry "key").isNone &&
                  (jsonField? statementEntry "href").isNone &&
                  (jsonField? statementEntry "leanCodePreviewKeys").isNone &&
                  jsonStringField? proofEntry "statementStatus" == some "formalized" &&
                  jsonStringField? proofEntry "proofStatus" == some "Lean code incomplete" &&
                  (firstAction proofEntry).any (fun action =>
                    jsonStringField? action "kind" == some "finish-native" &&
                    jsonStringField? action "stage" == some "proof" &&
                    (jsonField? action "requirement").isSome &&
                    (jsonField? action "realization").isSome &&
                    (jsonField? action "statementStatus").isNone &&
                    (jsonField? action "proofStatus").isNone) &&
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
              jsonStringField? entry "href" == some "sect0001.html#alias_proof" &&
              (jsonField? entry "leanCodePreviewKeys").isNone
        | _ => false
    | .error _ => false

-- Ordinary navigation, the explicit proof and the default popup are independent.
#eval show IO Unit from do
    let anchorProofKey : Informal.Realizations.RealizationKey := ⟨label "override_anchor", `Proj, `lean, `proof⟩
    let anchorReqKey : Informal.Realizations.RequirementKey :=
      .named (.declaration anchorProofKey ⟨⟨some `lean, `Proj⟩, "Foo"⟩) `proof
    let facetTargetKey : Informal.Realizations.RealizationKey := ⟨label "override_facet", `Proj, `lean, `statement⟩
    let manifest : ManifestFile := {
      frontier := fixtureSnapshot {
        actions := #[
          { action := .finishNative anchorReqKey, anchors := #[anchorProofKey] },
          { action := .createTarget facetTargetKey, anchors := #[facetTargetKey] }]
      }
      nodes := #[
        {
          label := label "override_facet"
          primaryKey := some "override_facet--statement"
          reference? := some (.facet .proof)
          assessment := some {}
        },
        {
          label := label "override_anchor"
          primaryKey := some "override_anchor--statement"
          reference? := some (.anchor "Anchor Title" (some "sect0002.html#custom_anchor"))
          assessment := some { statement := some .complete, proof := some .unfinished }
        },
        {
          label := label "override_anchor_none"
          primaryKey := some "override_anchor_none--statement"
          reference? := some (.anchor "Anchor Without Href" none)
          assessment := none
        },
        {
          label := label "bodyless_with_href"
          primaryKey := none
          bodyless := some {
            label := label "bodyless_with_href"
            authoredLabel := "bodyless_with_href"
            title := "Bodyless Lemma"
            kind := some .lemma
            href := some "sect0003.html#bodyless"
          }
          assessment := none
        }
      ]
      previews := #[
        {
          key := "override_facet--statement", targetKind := .block, label := label "override_facet"
          defaultPreview := true
          facet := .statement, kind := some .theorem, title := "Theorem 1", href := some "sect0001.html#stmt"
        },
        {
          key := "override_facet--proof", targetKind := .block, label := label "override_facet"
          facet := .proof, kind := some .theorem, title := "Proof of Theorem 1", href := some "sect0001.html#prf"
        },
        {
          key := "override_anchor--statement", targetKind := .block, label := label "override_anchor"
          facet := .statement, kind := some .lemma, title := "Lemma 2", href := some "sect0002.html#stmt"
        },
        {
          key := "override_anchor--proof", targetKind := .block, label := label "override_anchor"
          defaultPreview := true
          facet := .proof, kind := some .lemma, title := "Proof of Lemma 2", href := some "sect0002.html#lemma_prf"
        },
        {
          key := "override_anchor_none--statement", targetKind := .block, label := label "override_anchor_none"
          defaultPreview := true
          facet := .statement, kind := some .lemma, title := "Lemma 3", href := some "sect0002.html#should_not_leak"
        }
      ]
    }
    let query (args : List String) := IO.ofExcept (executeQuery manifest args)
    let listed (args : List String) (field name : String) : IO Json := do
      let rows ← IO.ofExcept ((← query args).getObjValAs? (Array Json) field)
      let some row := rows.find? (fun r => jsonStringField? r "label" == some name)
        | throw <| IO.userError s!"{args} omitted {name}"
      return row
    let check (via : String) (row : Json) (title : String) (href : Option Json) : IO Unit := do
      unless jsonStringField? row "title" == some title && jsonField? row "href" == href do
        throw <| IO.userError s!"{via} selected the wrong title or destination: {row.compress}"
    let anchor := "override_anchor"
    let statement := "sect0002.html#custom_anchor"
    let checkAnchor (via : String) (row : Json) := check via row "Anchor Title" (some (.str statement))
    let node ← query ["node", anchor]
    checkAnchor "node" node
    check "node.proof" (← IO.ofExcept (node.getObjVal? "proof")) "Proof of Lemma 2"
      (some (.str "sect0002.html#lemma_prf"))
    checkAnchor "node-compact" (← query ["node-compact", anchor])
    for (selector, field) in [("labels", "labels"), ("work-queue", "entries")] do
      checkAnchor selector (← listed [selector] field anchor)
    let facet := "override_facet"
    let proof := "sect0001.html#prf"
    let checkFacet (via : String) (row : Json) := check via row "Theorem 1" (some (.str proof))
    checkFacet "node" (← query ["node", facet])
    checkFacet "labels" (← listed ["labels"] "labels" facet)
    for flags in [[], ["--full"]] do
      let args := ["frontier", anchor] ++ flags
      checkAnchor (toString args) (← IO.ofExcept ((← query args).getObjVal? "target"))
      let backlog := "prose-backlog" :: flags
      checkFacet (toString backlog) (← listed backlog "entries" facet)
    let noHref := "override_anchor_none"
    check "labels" (← listed ["labels"] "labels" noHref) "Anchor Without Href" none
    let target ← IO.ofExcept ((← query ["frontier", noHref]).getObjVal? "target")
    check "frontier" target "Anchor Without Href" (some .null)
    check "bodyless" (← listed ["labels"] "labels" "bodyless_with_href") "Bodyless Lemma"
      (some (.str "sect0003.html#bodyless"))
    checkAnchor "search" (← listed ["search", "Anchor Title"] "labels" anchor)
    unless jsonArrayField? (← query ["search", "Lemma 2"]) "labels" == some #[] do
      throw <| IO.userError "Search matched a noncanonical title"
    let graph := manifest.toGraphModel
    for (name, title, href, popup) in [
        (facet, "Theorem 1", some proof, "override_facet--statement"),
        (anchor, "Anchor Title", some statement, "override_anchor--proof"),
        (noHref, "Anchor Without Href", none, "override_anchor_none--statement")] do
      unless graph.nodes.any (fun n => n.label == label name && n.title == title &&
          n.href == href && n.previewKey.map (·.value) == some popup) do
        throw <| IO.userError s!"Graph disagrees on the ordinary reference or popup for {name}"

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

-- The group title lives only in the catalog: a bodyless member is found by it,
-- and the CLI reports it as `parentTitle`.
/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    let member := label "bodyless_member"
    let group := label "commutative_group"
    let manifest := { sampleManifest with
      groups := #[{ label := group, title := "Commutative laws", declared := true }]
      nodes := sampleManifest.nodes.push {
        label := member, assessment := none
        bodyless := some { label := member, title := "Bodyless member", parent := some group } } }
    let found := match executeQuery manifest ["search", "commutative laws"] with
      | .ok json =>
        match jsonArrayField? json "labels" with
        | some labels =>
          jsonArrayHasStringField labels "label" "bodyless_member" &&
            !jsonArrayHasStringField labels "label" "addition_assoc"
        | none => false
      | .error _ => false
    let reported := match executeQuery manifest ["node", "bodyless_member"] with
      | .ok json => jsonStringField? json "parentTitle" == some "Commutative laws"
      | .error _ => false
    found && reported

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
              (jsonField? byKind "definition" >>= (jsonNatField? · "total")) == some 1 &&
              (jsonField? byKind "theorem" >>= (jsonNatField? · "total")) == some 1 &&
              (jsonField? byTag "starter" >>= (jsonNatField? · "total")) == some 2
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
              (jsonField? byKind "corollary" >>= (jsonNatField? · "total")) == some 1 &&
              (jsonField? byTag "external-source" >>= (jsonNatField? · "total")) == some 1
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
    match executeQueryResult sampleManifest ["node", "missing_label"] with
    | .ok (.error missing) =>
        let json := missing.toJson
        missing == { label := "missing_label" } &&
          jsonHasApiStability json &&
          jsonStringField? json "error" == some "unknown-label" &&
          jsonStringField? json "label" == some "missing_label"
    | _ => false

/- A code-only preview resolves when every Lean code panel it lists has a body,
and never through itself. -/
/-- info: true -/
#guard_msgs in
#eval
  let key := "informal:code_shell:statement"
  let entry : Informal.PreviewManifest.Entry := {
    key, targetKind := .block, label := label "code_shell", facet := .statement
    title := "Code shell", codeOnlyPreview := true }
  let member := { entry with key := "member", targetKind := .leanDecl, codeOnlyPreview := false }
  let panel : Informal.PreviewManifest.HtmlCache.Entry := { key := member.key, html := "<pre>x</pre>" }
  let resolves (keys : Array String) (cache : Array Informal.PreviewManifest.HtmlCache.Entry) :=
    (Informal.PreviewManifest.PreviewArtifactIndex.ofArtifacts
      { previews := #[{ entry with leanCodePreviewKeys := keys }, member] } { entries := cache }).resolves key
  resolves #[member.key] #[panel] && !resolves #[] #[panel] && !resolves #[member.key] #[] &&
    !resolves #[key, member.key] #[panel, { key, html := "<p>self</p>" }]

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  writeManifestOnlySite site sampleManifest
  let manifest ← VersoBlueprint.Vbp.readManifestForSite site
  pure <| match executeQuery manifest ["labels"] with
    | .ok json =>
        let labels := jsonArrayField? json "labels" |>.getD #[]
        jsonArrayHasStringField labels "label" "addition_assoc"
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  let rejects := fun (entry : Informal.PreviewManifest.Entry) (expected : String) => do
    let file := { sampleManifest with previews := sampleManifest.previews.push entry }
    writeManifestOnlySite site file
    try
      let _ ← VersoBlueprint.Vbp.readManifestForSite site
      pure false
    catch err => pure (err.toString.contains expected)
  let entry := sampleManifest.previews[1]!
  let duplicate := { entry with key := "addition_assoc--proof", facet := .proof }
  let invalid := { entry with key := "bad-default", targetKind := .leanDecl }
  return (← rejects duplicate "duplicate default preview for addition_assoc") &&
    (← rejects invalid "default preview must identify a node")

/-- info: true -/
#guard_msgs in
#eval do
  let site ← freshVbpFixtureRoot
  let staleManifestJson := Json.mkObj [
    ("previews", Json.arr #[]),
    ("realizationDocuments", Json.arr #[]),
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
    ("realizationDocuments", Json.arr #[]),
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
    match VersoBlueprint.Vbp.Main.parseQuerySiteOptions ["--site", "_out/custom", "node", "addition_assoc"] with
    | .ok opts =>
        opts.site.toString == "_out/custom" &&
          opts.rest == ["node", "addition_assoc"]
    | .error _ => false

/-- info: true -/
#guard_msgs in
#eval
  show Bool from
    match VersoBlueprint.Vbp.Main.parseQuerySiteOptions ["--site"] with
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
      !(VersoBlueprint.Vbp.Main.parseQuerySiteOptions ["--site", path]).isOk) &&
    ["./-site", " output with spaces "].all (fun path =>
      match VersoBlueprint.Vbp.Main.parseBuildOptions ["--output", path] {},
          VersoBlueprint.Vbp.Main.parseQuerySiteOptions ["labels", "--site", path] with
      | .ok build, .ok query =>
          build.output.toString == path && query.site.toString == path && query.rest == ["labels"]
      | _, _ => false)

open Verso Genre Manual in
#docs (Manual) originalRouteDoc "Clean rebuild" :=
:::::::
# Old Chapter

An original chapter.

## Old Section

A section under the original chapter.

# Removed Chapter

A chapter that is removed on rebuild.
:::::::

open Verso Genre Manual in
#docs (Manual) rebuiltRouteDoc "Clean rebuild" :=
:::::::
# Renamed Chapter

The current chapter.
:::::::

-- Rebuilding into the same output replaces the generated HTML: removed routes
-- disappear, and files added by hand are removed with a warning. These chapters
-- carry no Blueprint previews.
open Verso Genre Manual VersoBlueprintTests.Blueprint.Support in
#eval withCapturedModel fun model => do
  let site ← freshVbpFixtureRoot
  let html := site / "html-multi"
  let config : Verso.Genre.Manual.RenderConfig := {
    destination := site, htmlDepth := 2, emitHtmlSingle := .no, features := {} }
  let generate text := Informal.buildSite (.standalone model) text []
    (by exact extension_impls%) (config := config)
  let (_, code) ← IO.FS.withIsolatedStreams <|
    generate originalRouteDoc.toPart
  unless code == 0 do throw <| IO.userError "Initial route fixture failed to render"
  let custom := html / "custom" / "index.html"
  IO.FS.createDirAll (html / "custom")
  IO.FS.writeFile custom "<!DOCTYPE html><html><title>Unmanaged page</title></html>"
  let embedded := html / "embedded" / "chapter" / "index.html"
  let embeddedHtml ← IO.FS.readFile (html / "Old-Chapter" / "index.html")
  IO.FS.createDirAll (html / "embedded" / "chapter")
  IO.FS.writeFile embedded embeddedHtml
  let (warnings, code) ← IO.FS.withIsolatedStreams <| generate rebuiltRouteDoc.toPart
  unless code == 0 && warnings.contains "custom/index.html" &&
      warnings.contains "embedded/chapter/index.html" && !warnings.contains "Old-Chapter/index.html" &&
      !(← custom.pathExists) && !(← embedded.pathExists) &&
      !(← (html / "Old-Chapter").pathExists) && !(← (html / "Removed-Chapter").pathExists) &&
      (← (html / "Renamed-Chapter" / "index.html").pathExists) do
    throw <| IO.userError s!"Expected a clean replacement with warnings for added files: {warnings}"

-- Shared locks and canonical paths, including aliases of missing destinations.
#eval show IO Unit from do
  let lockDir ← freshVbpFixtureRoot
  let site5Parent ← freshVbpFixtureRoot
  IO.FS.createDirAll site5Parent
  let site5 := site5Parent / "site"
  let key5Before ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey site5
  let key5Dot ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (site5 / ".")
  let key5Slash ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (System.FilePath.mk s!"{site5}/")
  let key5MissingDotDot ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (site5Parent / "new-parent" / ".." / "site")
  unless key5Before == key5Dot && key5Before == key5Slash && key5Before == key5MissingDotDot do
    throw <| IO.userError "canonicalOutputPathKey must normalize '.', trailing '/', and missing-tail '..' before creation"
  -- Fresh ASCII case aliases and cross-boundary Unicode normalization / case-folding /
  -- ignorable aliases must serialize unconditionally even inside an empty parent directory,
  -- while distinct pure-ASCII sibling destinations run concurrently. Exercise the pure-ASCII
  -- concurrency assertions inside an exclusively created `IO.FS.withTempDir` (independent of
  -- whether the checkout path itself contains non-ASCII characters), and also cover a non-ASCII
  -- ancestor directory.
  IO.FS.withTempDir fun tmpDir => do
    let emptyParent ← VersoBlueprint.OutputTransaction.resolveCanonicalOutputPath tmpDir
    let isVerifiedAsciiRoot := !emptyParent.toString.toList.any (·.val >= 128)
    let aliasLockDir ← freshVbpFixtureRoot
    let keyEmptyLower ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (emptyParent / "site")
    let keyEmptyUpper ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (emptyParent / "Site")
    let keySiblingA ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (emptyParent / "site-a")
    let keySiblingB ← VersoBlueprint.OutputTransaction.canonicalOutputPathKey (emptyParent / "site-b")
    unless keyEmptyLower == keyEmptyUpper && keySiblingA != keySiblingB do
      throw <| IO.userError "canonicalOutputPathKey must coalesce ASCII case aliases while separating distinct ASCII paths"
    let lockConflict (held other : System.FilePath) : IO Bool :=
      VersoBlueprint.OutputTransaction.withBuildOutputLock aliasLockDir held do
        return (← VersoBlueprint.OutputTransaction.tryWithBuildOutputLock aliasLockDir other (pure ())).isNone
    let lockPathAsciiK ← VersoBlueprint.OutputTransaction.buildLockPath aliasLockDir (emptyParent / "K")
    let lockPathKelvin ← VersoBlueprint.OutputTransaction.buildLockPath aliasLockDir (emptyParent / "K")
    let lockPathEcoleUpper ← VersoBlueprint.OutputTransaction.buildLockPath aliasLockDir (emptyParent / "École")
    let lockPathEcoleNfd ← VersoBlueprint.OutputTransaction.buildLockPath aliasLockDir (emptyParent / "e\u0301cole")
    unless lockPathKelvin == VersoBlueprint.OutputTransaction.buildNonAsciiBarrierLockPath aliasLockDir &&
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
    let lockPathNonAsciiAncA ← VersoBlueprint.OutputTransaction.buildLockPath aliasLockDir (nonAsciiAncestor / "site-a")
    let lockPathNonAsciiAncB ← VersoBlueprint.OutputTransaction.buildLockPath aliasLockDir (nonAsciiAncestor / "site-b")
    unless lockPathNonAsciiAncA == VersoBlueprint.OutputTransaction.buildNonAsciiBarrierLockPath aliasLockDir &&
        lockPathNonAsciiAncB == lockPathNonAsciiAncA &&
        (← lockConflict (nonAsciiAncestor / "site-a") (nonAsciiAncestor / "site-b")) do
      throw <| IO.userError "destinations under a non-ASCII ancestor must serialize via the barrier lock"
    IO.FS.createDirAll (emptyParent / "École")
    unless (← lockConflict (emptyParent / "École") (emptyParent / "école")) &&
        (← lockConflict (emptyParent / "École") (emptyParent / "e\u0301cole")) &&
        (← VersoBlueprint.OutputTransaction.tryWithBuildOutputLock aliasLockDir (emptyParent / "K") (pure ())).isSome &&
        (← VersoBlueprint.OutputTransaction.tryWithBuildOutputLock aliasLockDir (emptyParent / "K") (pure ())).isSome do
      throw <| IO.userError "withBuildOutputLock must preserve Unicode serialization after creation and release locks on exit"
  -- Windows drive-relative paths are rejected; drive-rooted and UNC roots are preserved.
  unless !(VersoBlueprint.OutputTransaction.validateOutputPathSyntax "C:site" (isWin := true)).isOk &&
      !(VersoBlueprint.OutputTransaction.validateOutputPathSyntax "C:" (isWin := true)).isOk &&
      !(VersoBlueprint.OutputTransaction.validateOutputPathSyntax "\\site" (isWin := true)).isOk &&
      !(VersoBlueprint.OutputTransaction.validateOutputPathSyntax "/site" (isWin := true)).isOk &&
      (VersoBlueprint.OutputTransaction.validateOutputPathSyntax "C:\\site" (isWin := true)).isOk &&
      (VersoBlueprint.OutputTransaction.validateOutputPathSyntax "C:/site" (isWin := true)).isOk &&
      (VersoBlueprint.OutputTransaction.validateOutputPathSyntax "\\\\server\\share\\site" (isWin := true)).isOk &&
      (VersoBlueprint.OutputTransaction.validateOutputPathSyntax "site" (isWin := true)).isOk &&
      (VersoBlueprint.OutputTransaction.validateOutputPathSyntax "C:site" (isWin := false)).isOk &&
      VersoBlueprint.OutputTransaction.splitAbsolutePathRoot "/a//./b/" (isWin := false) == ("/", #["a", "b"]) &&
      VersoBlueprint.OutputTransaction.splitAbsolutePathRoot "c:/Users/./out/" (isWin := true) == ("C:\\", #["Users", "out"]) &&
      VersoBlueprint.OutputTransaction.splitAbsolutePathRoot "\\\\server\\share\\dir\\..\\site\\" (isWin := true) ==
        ("\\\\server\\share", #["dir", "..", "site"]) do
    throw <| IO.userError "Windows path syntax validation or splitAbsolutePathRoot failed"
  -- Default POSIX lock dir lives under `/tmp` with a single numeric UID identity (independent of `TMPDIR` / `PATH`).
  if !System.Platform.isWindows then
    let defaultLock ← VersoBlueprint.OutputTransaction.defaultBuildLockDir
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
      discard <| VersoBlueprint.OutputTransaction.canonicalOutputPathKey danglingLink
      pure false
    catch _ =>
      pure true
  unless danglingRejected do
    throw <| IO.userError "canonicalOutputPathKey must reject dangling symlinks"
  let lockPath5Before ← VersoBlueprint.OutputTransaction.buildLockPath lockDir site5
  VersoBlueprint.OutputTransaction.withBuildOutputLock lockDir site5 do
    let probe ← IO.FS.Handle.mk lockPath5Before .append
    if (← probe.tryLock (exclusive := true)) then
      let _ ← probe.unlock.toBaseIO
      throw <| IO.userError "First-build lock failed to hold exclusive lock before outputDir exists"
  if ← site5.pathExists then
    throw <| IO.userError "First-build lock must not create the output"
  IO.FS.createDirAll (site5Parent / "new-parent")
  IO.FS.createDirAll site5
  -- Lock path must stay identical after `site5` and `new-parent` exist, and via a valid symlink alias.
  let validLink := site5Parent / "site-link"
  let lnValid ← IO.Process.output {
    cmd := "ln", args := #["-s", "site", validLink.toString] }
  unless lnValid.exitCode == 0 do
    throw <| IO.userError s!"Failed to create valid symlink fixture: {lnValid.stderr}"
  let lockPath5After ← VersoBlueprint.OutputTransaction.buildLockPath lockDir site5
  let lockPath5DotDotAfter ← VersoBlueprint.OutputTransaction.buildLockPath lockDir (site5Parent / "new-parent" / ".." / "site")
  let lockPath5Symlink ← VersoBlueprint.OutputTransaction.buildLockPath lockDir validLink
  let lockPath5UpperAfter ← VersoBlueprint.OutputTransaction.buildLockPath lockDir (site5Parent / "Site")
  unless lockPath5After == lockPath5Before &&
      lockPath5DotDotAfter == lockPath5Before &&
      lockPath5Symlink == lockPath5Before &&
      lockPath5UpperAfter == lockPath5Before do
    throw <| IO.userError "buildLockPath must stay identical after creation, through '..', case aliases, and valid symlinks"
  -- Permission errors during canonicalization must propagate.
  if let .ok idOut ← (IO.Process.output { cmd := "id", args := #["-u"] }).toBaseIO then
    if idOut.exitCode == 0 && idOut.stdout.trimAscii.toString != "0" then
    let chmod (mode : String) (p : System.FilePath) : IO Unit := do
      let out ← IO.Process.output { cmd := "chmod", args := #[mode, p.toString] }
      unless out.exitCode == 0 do
        throw <| IO.userError s!"chmod {mode} {p} failed: {out.stderr}"
    let lockedParent := site5Parent / "locked-parent"
    IO.FS.createDirAll lockedParent
    chmod "000" lockedParent
    try
      let failed6c ←
        try
          discard <| VersoBlueprint.OutputTransaction.canonicalOutputPathKey (lockedParent / "child")
          pure false
        catch _ =>
          pure true
      unless failed6c do
        throw <| IO.userError "canonicalOutputPathKey must propagate permission errors"
    finally
      let _ ← (chmod "700" lockedParent).toBaseIO

-- Single-page builds leave unmarked multi-page output untouched.
open Verso Genre Manual VersoBlueprintTests.Blueprint.Support in
#eval withCapturedModel fun model => do
  let site7Parent ← freshVbpFixtureRoot
  let site7 := site7Parent / "site"
  let html := site7 / "html-multi"
  IO.FS.createDirAll html
  IO.FS.writeFile (html / "index.html") "unmanaged"
  let cfg : RenderConfig := {
    destination := site7, htmlDepth := 2, emitHtmlSingle := .no, features := {} }
  let generate (config : RenderConfig) := IO.FS.withIsolatedStreams <|
    Informal.buildSite (.standalone model) originalRouteDoc.toPart []
      (by exact extension_impls%) (config := config)
  let (_, single) ← generate { cfg with emitHtmlSingle := .immediately, emitHtmlMulti := .no }
  let refused ← try
      discard <| generate cfg
      pure false
    catch err => pure (err.toString.contains html.toString && err.toString.contains "different output")
  unless single == 0 && refused &&
      (← IO.FS.readFile (html / "index.html")) == "unmanaged" &&
      !(← (html / VersoBlueprint.OutputTransaction.markerName).pathExists) do
    throw <| IO.userError "Unmarked multi-page tree was adopted or blocked another format"

-- The CLI handoff lives until child exit and is cleaned up with the stage.
open VersoBlueprint.OutputTransaction in
#eval show IO Unit from do
  let root ← freshVbpFixtureRoot
  let site := root / "site"
  IO.FS.createDirAll root
  discard <| VersoBlueprint.OutputTransaction.run site fun stage => pure do
    let (_, path) ← handoffEnv site stage root
    let some h ← readHandoff? stage path | throw <| IO.userError "Missing output handoff"
    unless h.lockedDestination == site.toString && h.workspaceRoot == root.toString do
      throw <| IO.userError "Output handoff roundtrip mismatch"
    IO.FS.createDir (stage / "html-single")
    IO.FS.writeFile (stage / "html-single" / "result") "ok"
    return 0
  unless (← root.readDir).size == 1 && (← site.readDir).size == 1 &&
      (← IO.FS.readFile (site / "html-single" / "result")) == "ok" do
    throw <| IO.userError "Leaked a private output handoff"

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
open Verso Genre Manual VersoBlueprintTests.Blueprint.Support in
#eval withCapturedModel fun model => do
  let plain := resourceFreeDoc.toPart
  let graphed := { plain with subParts := plain.subParts ++ catalogGraphDoc.toPart.subParts }
  let mut queues := #[]
  for doc in #[plain, graphed] do
    let site ← freshVbpFixtureRoot
    let config : Verso.Genre.Manual.RenderConfig := {
      destination := site, emitHtmlSingle := .no, features := {} }
    let (output, code) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite (.standalone model) doc [] (by exact extension_impls%) (config := config)
    unless code == 0 do throw <| IO.userError s!"Could not generate included node fixture: {output}"
    let manifest ← VersoBlueprint.Vbp.readManifestForSite site
    let some row := manifest.findNodeRow? "query-bodyless"
      | throw <| IO.userError "Missing included occurrence without a preview resource"
    unless row.primaryKey.isNone && row.bodyless.any (fun node => !node.title.isEmpty && node.href.isSome) &&
        row.assessment.isSome && (manifest.findQueryableEntriesByLabel "query-bodyless").isEmpty do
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
        jsonStringField? item "proofStatus" == some "no proof status" &&
        (jsonArrayField? item "actions").any (fun actions =>
          actions.any (fun action =>
            jsonStringField? action "kind" == some "finish-native" &&
            jsonStringField? action "stage" == some "implementation" &&
            (jsonField? action "requirement").isSome &&
            (jsonField? action "statementStatus").isNone &&
            (jsonField? action "proofStatus").isNone))) do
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
    let frontier := manifest.frontier.toWork
    unless frontier.requirements.any (fun row =>
        row.key == nativeAction && row.status == .pending && row.ordinaryNative) do
      throw <| IO.userError "Generated implementation action lacks a pending ordinary requirement"
    let withFrontier (replacement : Informal.Frontier.Work) :=
      { manifest with frontier := fixtureSnapshot replacement manifest.frontier }
    let withAssessment (update : Informal.Validation.NodeAssessment → Informal.Validation.NodeAssessment) :=
      { manifest with nodes := manifest.nodes.map fun current =>
        if current.label == label "query-actionable" then
          { current with assessment := current.assessment.map update }
        else current }
    let withAction (key : Informal.Realizations.RequirementKey) :
        Informal.Frontier.Work := {
      frontier with
      requirements := frontier.requirements.push {
        key, prerequisites := #[], status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true }
      actions := frontier.actions.push { action := .finishNative key, anchors := key.subject.realization?.toArray } }
    let .named (.declaration key object) stage := nativeAction
      | throw <| IO.userError "Expected a native declaration action"
    let retarget (node : Lean.Name) : Informal.Realizations.RequirementKey :=
      .named (.declaration { key with node } object) stage
    let cli (command : List String → IO UInt32) (args : List String) :=
      IO.FS.withIsolatedStreams (command (["--site", site.toString] ++ args))
    let offsite := retarget (label "query-offsite-helper")
    writeManifestOnlySite site (withFrontier (withAction offsite))
    let (queueOut, queueCode) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
    let (statusOut, statusCode) ← cli VersoBlueprint.Vbp.Main.query ["status", "query-actionable"]
    unless queueCode == 0 && statusCode == 0 &&
        (Json.parse queueOut).toOption == some queue &&
        (Json.parse statusOut).toOption == some actionableStatus do
      throw <| IO.userError s!"An off-site pending action changed the CLI results: {queueOut} {statusOut}"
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
      writeManifestOnlySite site invalid
      let (queueOut, queueCode) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
      let (statusOut, statusCode) ← cli VersoBlueprint.Vbp.Main.query ["status", "query-actionable"]
      unless queueCode == 1 && statusCode == 1 && [queueOut, statusOut].all (·.contains diagnostic) do
        throw <| IO.userError s!"CLI accepted inconsistent persisted work: {queueOut} {statusOut}"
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
    writeManifestOnlySite site corrupted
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

private def frontierNode (label : Name) (assessment : Option Informal.Validation.NodeAssessment) :
    Informal.PreviewManifest.NodeRow :=
  { label, bodyless := some { label, title := label.toString }, assessment }

-- These navigation fixtures supply no project progress or completion selection.
private def frontierFixture (label : Name) (frontier : Informal.Frontier.Work)
    (assessment : Option Informal.Validation.NodeAssessment := some {}) : ManifestFile :=
  { nodes := #[frontierNode label assessment], frontier := fixtureSnapshot frontier }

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
set_option verso.blueprint.externalCode.strictResolve false in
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
    .named (.declaration unresolvedRealKey unresolvedObj) `proof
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

open Verso Genre Manual VersoBlueprintTests.Blueprint.Support in
#eval withCapturedModel fun model => do
  let site ← freshVbpFixtureRoot
  let config : Verso.Genre.Manual.RenderConfig := {
    destination := site, emitHtmlSingle := .no, features := {} }
  let (output, code) ← IO.FS.withIsolatedStreams <|
    Informal.buildSite (.standalone model) liveAuditRenderedDoc.toPart [] (by exact extension_impls%) (config := config)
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
      if (key matches .named _ `proof) && key.subject.realization?.any (·.node == label "live-audit-gap") then some key else none
    | _ => none)
    | throw <| IO.userError "Missing the proof action for the persisted validation control"
  let .declaration realization object := proof.subject
    | throw <| IO.userError "Expected a declaration proof requirement"
  let statement : Informal.Realizations.RequirementKey :=
    .named (.declaration { realization with role := `statement } object) `statement
  unless frontier.requirements.any (fun row =>
      row.key == proof && row.ordinaryNative && row.status == .pending && row.prerequisites.contains statement) &&
      frontier.requirements.any (fun row => row.key == statement && row.status == .complete) do
    throw <| IO.userError "Expected a pending ordinary proof with its completed statement prerequisite"
  let cli (command : List String → IO UInt32) (args : List String) :=
    IO.FS.withIsolatedStreams (command (["--site", site.toString] ++ args))
  let (out, code) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
  unless code == 0 do throw <| IO.userError s!"The unmodified proof fixture failed its work queue: {out}"
  let actions := frontier.actions.filter (·.action != .finishNative proof)
  let incomplete := { manifest with frontier := fixtureSnapshot { frontier.toWork with actions } frontier }
  writeManifestOnlySite site incomplete
  let (queryOut, queryCode) ← cli VersoBlueprint.Vbp.Main.query ["work-queue"]
  let diagnostic := "missing finishNative action for pending ordinary requirement"
  unless queryCode == 1 && queryOut.contains diagnostic do
    throw <| IO.userError s!"CLI accepted missing persisted proof work: {queryOut}"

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
    let relation : Informal.Frontier.RelationIncidence := {
      spec := .authored `P `correspondence .correspondence #[key] #[leanKey] none
      standing := .complete, correspondenceResult := some { status := .complete }
      claims := #[{ name := `alignment, interpretation := "Same statement", standing := .complete }] }
    let manifest := withNodeRows fixture (fun _ => some {})
    let manifest := { manifest with frontier := fixtureSnapshot { snapshot.frontier with relations := #[relation] } }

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
    let model : Informal.Frontier.RealizationRow := {
      key := { key with format }, project := "P", planned := true, standing := .stub }
    let manifest := withNodeRows fixture (fun _ => some {})
    let manifest := { manifest with frontier := fixtureSnapshot { realizations := #[model] } }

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
    key := .named (.declaration key object) `proof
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
    let (_, capturedFrontier, _) := snapshot.completionWithFrontier
    let uses := capturedFrontier.uses.filter (·.source.node == root)
    unless uses.size == 2 &&
        uses.any (fun row => row.defaultVisible && row.resolutionOutcome.diagnostic.isNone) &&
        uses.any (fun row => !row.defaultVisible && row.resolutionOutcome.diagnostic.isSome) do
      throwError "Expected complete visible and failing hidden uses in the captured frontier"
    let occurrence : PreviewManifest.NodeOccurrenceMetadata := {
      label := root, title := "Off-site visibility", statementUses := snapshot.defaultGraphUses root `statement }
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
  let relation : TranslationKey := .authored `P `formalize
  let check : RequirementKey := .named (.realization leanTarget) `checked
  let review : RequirementKey := .named (.translation relation) `review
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
  let claimReview : RequirementKey := .named (.claim claim) `review
  let claimed ← withMockEvidence { checked with
    claims := #[contribution `claim { key := claim, interpretation := "Alignment of statements", required := #[claimReview] }]
    requirements := checked.requirements.push (contribution `claimReview {
      key := claimReview, expected := .review `statement_correspondence `MockReviewer }) }
    `claimApproval claimReview mockReview
  let coverageKey : TranslationKey := .authored relation.project (Name.mkSimple "foo.bar»")
  let contextKey : TranslationKey := .authored relation.project (Name.str (.mkSimple "foo") "bar»")
  expect "The typed translation keys collide only after public serialization"
    (coverageKey != contextKey && toJson coverageKey == toJson contextKey)
  let contextReview : RequirementKey := .named (.translation contextKey) `review
  let colliding := { checked with translations := #[
    contribution `coverageOnly { definition with key := coverageKey },
    contribution `reviewedContext {
      definition with key := contextKey, source := #[leanSource, ⟨prose, .context⟩], required := #[contextReview] }] }
  let colliding ← withMockEvidence (addReview colliding contextReview) `contextApproval contextReview mockReview
  expect "Colliding display names cannot redirect a frontier identity"
    ((Informal.Frontier.publicKeyIssues (← registry colliding)).any
      (·.code == DiagnosticCode.unsupportedPublicFrontierKey))
  let collidingClaims := { checked with claims := #[
    contribution `first { key := ⟨relation, Name.mkSimple "foo.bar»"⟩, interpretation := "First" },
    contribution `second { key := ⟨relation, Name.str (.mkSimple "foo") "bar»"⟩, interpretation := "Second" }] }
  expect "Claims without requirements also have public identities"
    ((Informal.Frontier.publicKeyIssues (← registry collidingClaims)).any
      (·.code == DiagnosticCode.unsupportedPublicFrontierKey))
  let targetReview : RequirementKey := .named (.realization leanTarget) `targetReview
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
    }
    let (_, frontier, _) := (Assessment.Snapshot.ofRegistry r).completionWithFrontier
    let manifest : ManifestFile := { nodes := #[row], frontier }

    let some resolved := manifest.index.resolveNode? row
      | throw <| IO.userError "expected resolved row for compact node test"
    let compact := VersoBlueprint.Vbp.Internal.nodeCompactJson manifest.index resolved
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
  }
  let (_, frontier, _) := (Assessment.Snapshot.ofRegistry editedRegistry).completionWithFrontier
  let editedManifest : ManifestFile := { nodes := #[editedRow], frontier }
  let some editedResolved := editedManifest.index.resolveNode? editedRow
    | throw <| IO.userError "expected resolved edited row for compact node test"
  let editedCompact := VersoBlueprint.Vbp.Internal.nodeCompactJson editedManifest.index editedResolved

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

-- Two policy links can share a project, display name and target.
#eval show IO Unit from do
  let node := `twoEditions
  let source (origin : Name) : RealizationKey := ⟨node, origin, `verso, `statement⟩
  let target : RealizationKey := ⟨node, `P, `lean, `statement⟩
  let editions := #[`First, `Second]
  let docs := (editions.map fun edition => capturedDocument (source edition) none).push
    (capturedDocument target (some `lean))
  let input : Input := {
    nodes := #[contribution node { label := node, title := "Two editions", kind := .definition }]
    documents := docs.map Prod.fst, realizations := docs.map Prod.snd }
  let policies : Array TranslationPolicy := editions.map fun origin => {
    kind := .formalization, sourceOrigin := origin, sourceFormat := `verso
    targetOrigin := target.origin, targetFormat := target.format
    requireReview := some (`faithful, `Alice) }
  let expanded ← IO.ofExcept ((Policies.expand input policies {}).mapError reprStr)
  let r ← registry expanded.input
  let (work, _) := Frontier.capture r #[] {} expanded.policyOverrides expanded.destinationRoles
  let site := frontierFixture node work
  let relations (options : List String) : IO (Array Json) := do
    let reply ← IO.ofExcept (executeQuery site (["frontier", node.toString] ++ options))
    IO.ofExcept (reply.getObjValAs? (Array Json) "relations")
  let compact ← relations []
  let full ← relations ["--full"]
  let keys (rows : Array Json) := rows.mapM fun row => IO.ofExcept (row.getObjValAs? TranslationKey "key")
  let actual ← keys compact
  expect "compact and full frontier preserve both policy identities under one display name"
    (actual == (← keys full) && actual.size == 2 && canonical actual == canonical (r.translations.map (·.key)) &&
      compact.all fun row => jsonStringField? row "name" == some "formalization (statement)" &&
        (jsonField? row "project").isNone)
  let addresses (rows : Array Json) := rows.map (jsonStringField? · "address")
  expect "links named alike carry distinct addresses, the same in compact and full rows"
    (addresses compact == addresses full && addresses compact == actual.map (some <| Informal.RealizationDisplay.linkAddress ·) &&
      (addresses compact)[0]? != (addresses compact)[1]?)

-- Compile-check the literal-binding staging example shown in `doc/reference/cli-query.md`.
section CliQueryDocExample
open Informal.Realizations Informal.Validation Informal.Translations in
private def docExampleAliceReviewReq : RequirementKey :=
  .policyReview
    (.policy {
      kind := .formalization
      source := ⟨`my_theorem, `Book, `verso, `statement⟩
      target := ⟨`my_theorem, `Book, `lean⟩
      slot := .statement
    })
    `faithful `Alice

private def docExampleStage : Lean.CoreM Unit :=
  Informal.Realizations.Authoring.stage `alice_reviews {
    reviews := #[{
      id := `alice_review_my_theorem
      requirement := docExampleAliceReviewReq
      binding := "vbp-binding-sha256-v6:..."
      observation := { criterion := `faithful, reviewer := `Alice, outcome := .passed }
    }]
    reviewSelections := #[{
      requirement := docExampleAliceReviewReq
      judgment := some `alice_review_my_theorem
    }]
  }
end CliQueryDocExample

-- Offline expected review bindings: exported on `RequirementRow.binding?` for
-- review contracts with available content only, projected on `outstanding`,
-- `why-not-complete`, and `frontier` `review-correspondence` actions, and
-- usable literally in `ReviewJudgment` + `ReviewSelection`.
#eval show IO Unit from do
  let node := `review_binding_demo
  let prose : RealizationKey := ⟨node, `Book, `verso, `statement⟩
  let native : RealizationKey := ⟨node, `Book, `lean, `statement⟩
  let checkReq : RequirementKey := .named (.realization native) `nativeCheck
  let buildSite (proseText : String) (judgment? : Option (String × Validation.Outcome))
      (nativePassed : Bool := true) : IO (ManifestFile × RequirementKey) := do
    let docKey : DocumentKey := ⟨Context.prose `Book, "demo/prose.verso"⟩
    let proseDoc := contribution `prose_doc { key := docKey, format := `verso, text := proseText : Document }
    let proseModel := contribution `prose_model {
      key := prose, context := Context.prose `Book, body := .materialized #[] #[docKey] : Realization }
    let (nativeDoc, nativeModel) := capturedDocument native (some `lean)
    let baseInput : Input := {
      nodes := #[contribution node { label := node, title := "Binding Demo", kind := .definition }]
      documents := #[proseDoc, nativeDoc]
      realizations := #[proseModel, { nativeModel with value.required := #[checkReq] }]
      requirements := #[contribution `native_req { key := checkReq, expected := .check `fixture }] }
    let withNative ← if nativePassed then
        withMockEvidence baseInput `native_obs checkReq
          (.check { validator := `fixture, outcome := .passed })
      else pure baseInput
    let policy : TranslationPolicy := {
      kind := .formalization, sourceOrigin := `Book, sourceFormat := `verso
      targetOrigin := `Book, targetFormat := `lean
      requireReview := some (`faithful, `Alice) }
    let expanded ← IO.ofExcept ((Policies.expand withNative #[policy] {}).mapError reprStr)
    let some reviewReq := expanded.input.requirements.findSome? fun c =>
      match c.value.expected with | .review .. => some c.value.key | _ => none
      | throw <| IO.userError "Expected generated policy review requirement"
    let finalInput := match judgment? with
      | none => expanded.input
      | some (literalBinding, outcome) =>
        let judgment : Validation.ReviewJudgment := {
          id := `alice_review, requirement := reviewReq, binding := literalBinding
          observation := { criterion := `faithful, reviewer := `Alice, outcome } }
        let evidence : Validation.Evidence := {
          id := judgment.id, requirement := judgment.requirement, binding := judgment.binding
          observation := .review judgment.observation }
        { expanded.input with
          evidence := expanded.input.evidence.push (contribution `alice_ev evidence)
          reviewSelections := expanded.input.reviewSelections.push
            (contribution `alice_sel { requirement := reviewReq, judgment := some judgment.id }) }
    let r ← registry finalInput
    let snap := Assessment.Snapshot.ofAssessment {} r #[] expanded {}
    let (counts, frontier, _) := snap.completionWithFrontier
    let manifest : ManifestFile := {
      completion := some counts.progress
      nodes := #[{
        frontierNode node (some (snap.assessmentFor node)) with
        completion := counts.byNode[node]? }]
      frontier }
    let roundTrip ← IO.ofExcept (manifest.encode >>= fromJson? (α := ManifestFile))
    return (roundTrip, reviewReq)

  let (openSite, reviewReq) ← buildSite "Initial statement prose" none
  let some reviewRow := openSite.frontier.requirements.find? (·.key == reviewReq)
    | throw <| IO.userError "Missing review requirement row in frontier"
  let some checkRow := openSite.frontier.requirements.find? (·.key == checkReq)
    | throw <| IO.userError "Missing native check requirement row in frontier"
  let some literalBinding := reviewRow.binding?
    | throw <| IO.userError "Review requirement row must carry expected binding?"
  expect "non-review requirements must not serialize binding?" checkRow.binding?.isNone
  expect "exported binding uses the active binding prefix" (literalBinding.startsWith "vbp-binding-sha256-")

  let checkOutstanding (site : ManifestFile) (query : List String)
      (expectedBinding : String) (expectedCode : String) : IO Unit := do
    let reply ← IO.ofExcept (executeQuery site query)
    let items ← IO.ofExcept (reply.getObjValAs? (Array Json) "outstanding")
    let some corr := items.find? (fun item => jsonStringField? item "kind" == some "correspondence")
      | throw <| IO.userError s!"Expected correspondence item in {query}: {reply.compress}"
    let bindings ← IO.ofExcept (corr.getObjValAs? (Array Json) "reviewBindings")
    let codes ← IO.ofExcept ((bindings[0]?).getD Json.null |>.getObjValAs? (Array String) "codes")
    expect s!"{query} must expose exact literal review binding and local code" <|
      bindings.size == 1 &&
      (bindings[0]?.bind (jsonField? · "requirement")) == some (toJson reviewReq) &&
      (bindings[0]?.bind (jsonStringField? · "criterion")) == some "faithful" &&
      (bindings[0]?.bind (jsonStringField? · "reviewer")) == some "Alice" &&
      (bindings[0]?.bind (jsonStringField? · "binding")) == some expectedBinding &&
      codes.contains expectedCode
  checkOutstanding openSite ["outstanding"] literalBinding DiagnosticCode.noCurrentReview
  checkOutstanding openSite ["why-not-complete", node.toString] literalBinding DiagnosticCode.noCurrentReview

  let frontierReply ← IO.ofExcept (executeQuery openSite ["frontier", node.toString])
  let actions ← IO.ofExcept (frontierReply.getObjValAs? (Array Json) "nextActions")
  let some revAction := actions.find? (fun a => jsonStringField? a "kind" == some "review-correspondence")
    | throw <| IO.userError s!"Expected review-correspondence action: {frontierReply.compress}"
  expect "frontier review-correspondence action must expose literal binding"
    (jsonStringField? revAction "binding" == some literalBinding)

  -- Unavailable content (empty prose document on a review requirement) must not export a review binding.
  let emptyRelKey : TranslationKey := .authored `Book `empty_prose_review
  let emptyReviewReq : RequirementKey := .named (.translation emptyRelKey) `faithfulReview
  let emptyDocKey : DocumentKey := ⟨Context.prose `Book, "demo/empty.verso"⟩
  let emptyProseDoc := contribution `empty_prose_doc { key := emptyDocKey, format := `verso, text := "" : Document }
  let emptyProseModel := contribution `empty_prose_model {
    key := prose, context := Context.prose `Book, body := .materialized #[] #[emptyDocKey] : Realization }
  let (emptyNativeDoc, emptyNativeModel) := capturedDocument native (some `lean)
  let emptyInput : Input := {
    nodes := #[contribution node { label := node, title := "Empty Binding Demo", kind := .definition }]
    documents := #[emptyProseDoc, emptyNativeDoc]
    realizations := #[emptyProseModel, emptyNativeModel]
    translations := #[contribution `empty_rel {
      key := emptyRelKey, kind := .correspondence, source := #[prose], target := #[native]
      required := #[emptyReviewReq] }]
    requirements := #[contribution `empty_rev_req {
      key := emptyReviewReq, expected := .review `faithful `Alice }] }
  let emptyReg ← registry emptyInput
  let emptySnap := Assessment.Snapshot.ofRegistry emptyReg
  let (emptyCounts, emptyFrontier, _) := emptySnap.completionWithFrontier
  let emptySite : ManifestFile := {
    completion := some emptyCounts.progress
    nodes := #[{ frontierNode node (some (emptySnap.assessmentFor node)) with completion := emptyCounts.byNode[node]? }]
    frontier := emptyFrontier }
  let some emptyRow := emptySite.frontier.requirements.find? (·.key == emptyReviewReq)
    | throw <| IO.userError "Missing empty-content review requirement row"
  expect "unavailable review content must not export binding?" emptyRow.binding?.isNone
  let emptyOut ← IO.ofExcept (executeQuery emptySite ["outstanding"])
  let emptyItems ← IO.ofExcept (emptyOut.getObjValAs? (Array Json) "outstanding")
  let some emptyCorr := emptyItems.find? (fun item => jsonStringField? item "kind" == some "correspondence")
    | throw <| IO.userError "Expected correspondence item for unavailable content"
  expect "unavailable review content omits reviewBindings"
    (jsonField? emptyCorr "reviewBindings").isNone

  -- A rejected review preserves its local rejection code on reviewBindings.
  let (rejectedSite, _) ← buildSite "Initial statement prose" (some (literalBinding, .failed))
  checkOutstanding rejectedSite ["outstanding"] literalBinding DiagnosticCode.reviewNotAccepted

  -- Pasting the queried literal binding into a passed, selected ReviewJudgment discharges the review.
  let (approvedSite, _) ← buildSite "Initial statement prose" (some (literalBinding, .passed))
  let approvedOut ← IO.ofExcept (executeQuery approvedSite ["outstanding"])
  expect "pasted literal binding discharges outstanding review"
    (jsonNatField? approvedOut "outstandingCount" == some 0)

  -- Editing the reviewed prose stales the pasted literal binding and yields a fresh binding.
  let (staleSite, _) ← buildSite "Edited statement prose" (some (literalBinding, .passed))
  let staleOut ← IO.ofExcept (executeQuery staleSite ["outstanding"])
  let staleItems ← IO.ofExcept (staleOut.getObjValAs? (Array Json) "outstanding")
  let some staleCorr := staleItems.find? (fun item => jsonStringField? item "kind" == some "correspondence")
    | throw <| IO.userError s!"Expected stale correspondence item: {staleOut.compress}"
  let staleBindings ← IO.ofExcept (staleCorr.getObjValAs? (Array Json) "reviewBindings")
  let some newBinding := staleBindings[0]?.bind (jsonStringField? · "binding")
    | throw <| IO.userError "Expected refreshed literal binding after prose edit"
  expect "editing reviewed content changes the exported literal binding and reopens the review"
    (jsonNatField? staleOut "outstandingCount" == some 1 && newBinding != literalBinding)

  -- Locally complete review blocked by an unfinished prerequisite is omitted from reviewBindings,
  -- while an open review on a claim of the same relation is still reported.
  let relKey : TranslationKey := .authored `Book `claim_demo
  let claimKey : ClaimKey := ⟨relKey, `statement_claim⟩
  let prereqReq : RequirementKey := .named (.realization native) `pendingPrereq
  let directRevReq : RequirementKey := .named (.translation relKey) `directReview
  let claimRevReq : RequirementKey := .named (.claim claimKey) `claimReview
  let docKey : DocumentKey := ⟨Context.prose `Book, "demo/claim.verso"⟩
  let proseDoc := contribution `claim_prose_doc { key := docKey, format := `verso, text := "Claim prose" : Document }
  let proseModel := contribution `claim_prose_model {
    key := prose, context := Context.prose `Book, body := .materialized #[] #[docKey] : Realization }
  let (nativeDoc, nativeModel) := capturedDocument native (some `lean)
  let claimBase : Input := {
    nodes := #[contribution node { label := node, title := "Claim Binding Demo", kind := .definition }]
    documents := #[proseDoc, nativeDoc]
    realizations := #[proseModel, { nativeModel with value.required := #[prereqReq] }]
    translations := #[contribution `claim_rel {
      key := relKey, kind := .correspondence, source := #[prose], target := #[native]
      required := #[directRevReq] }]
    claims := #[contribution `claim_row {
      key := claimKey, interpretation := "Direct claim", required := #[claimRevReq] }]
    requirements := #[
      contribution `prereq_req { key := prereqReq, expected := .check `fixture },
      contribution `direct_rev_req {
        key := directRevReq, expected := .review `faithful `Alice, prerequisites := #[prereqReq] },
      contribution `claim_rev_req {
        key := claimRevReq, expected := .review `sound `Bob }] }
  let r0 ← registry claimBase
  let some directBinding := r0.bindingFor directRevReq
    | throw <| IO.userError "Expected binding for direct review"
  let some claimBinding := r0.bindingFor claimRevReq
    | throw <| IO.userError "Expected binding for claim review"
  let directEv : Validation.Evidence := {
    id := `alice_direct, requirement := directRevReq, binding := directBinding
    observation := .review { criterion := `faithful, reviewer := `Alice, outcome := .passed } }
  let claimWithApprovedDirect : Input := { claimBase with
    evidence := #[contribution `alice_direct_ev directEv]
    reviewSelections := #[contribution `alice_direct_sel {
      requirement := directRevReq, judgment := some `alice_direct }] }
  let r1 ← registry claimWithApprovedDirect
  let snap1 := Assessment.Snapshot.ofRegistry r1
  let (counts1, frontier1, _) := snap1.completionWithFrontier
  let claimManifest : ManifestFile := {
    completion := some counts1.progress
    nodes := #[{ frontierNode node (some (snap1.assessmentFor node)) with completion := counts1.byNode[node]? }]
    frontier := frontier1 }
  let claimOut ← IO.ofExcept (executeQuery claimManifest ["outstanding"])
  let claimItems ← IO.ofExcept (claimOut.getObjValAs? (Array Json) "outstanding")
  let some claimCorr := claimItems.find? (fun item => jsonStringField? item "kind" == some "correspondence")
    | throw <| IO.userError s!"Expected correspondence item for claim fixture: {claimOut.compress}"
  let claimBindings ← IO.ofExcept (claimCorr.getObjValAs? (Array Json) "reviewBindings")
  expect "locally complete blocked review is omitted while open claim review is exported" <|
    claimBindings.size == 1 &&
    (claimBindings[0]?.bind (jsonField? · "requirement")) == some (toJson claimRevReq) &&
    (claimBindings[0]?.bind (jsonStringField? · "binding")) == some claimBinding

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
    contribution key.origin { key := .authored key.origin `policy, kind := .formalization, source := #[prose], target := #[key] }
  let addChecked (input : Input) (key : RealizationKey) : IO Input := do
    let (doc, model) := capturedDocument key (some `lean)
    let req : RequirementKey := .named (.realization key) `complete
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
      (.authored key.origin `policy, ⟨.formalization, prose, key.base, .statement⟩))
  let check (input : Input) (expected : Array Action) (edges : Array UseEdge := #[unresolvedCitation])
      (owners : Std.HashMap TranslationKey Policies.Obligation := owners) : IO Work := do
    let r ← registry input
    let roles := Policies.destinationRoles r.contributions.baseClassifications {} r.nodes r.realizations
    let (frontier, _) := Frontier.capture r edges {} owners roles
    let manifest := frontierFixture root frontier
    let roundTrip ← IO.ofExcept (manifest.encode >>= fromJson? (α := ManifestFile))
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
    let (frontier, _) := Frontier.capture r #[citation] {} expanded.policyOverrides expanded.destinationRoles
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
  let proofOwner : TranslationKey := .authored target₁.origin `proofPolicy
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
    let result ← IO.ofExcept <| executeQuery (frontierFixture informalKey.node (Frontier.capture r #[] {} {} {}).1)
      ["frontier", informalKey.node.toString]
    return (r.coverageResult translationKey).any (·.status == .pending) &&
      (r.localResult reviewKey).diagnostics.any (·.code == code) &&
      (← typedActions result).contains (.reviewCorrespondence reviewKey)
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
    let (snapshot, _) := Frontier.capture r #[] {} {} {}
    expect "Unavailable exact review inputs suppress the action"
      ((r.requirementAvailabilityFor reviewKey).any (! ·.isEmpty) &&
        !snapshot.actions.any (·.action == .reviewCorrespondence reviewKey))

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
  let check (key : RealizationKey) (object : ObjectKey) : RequirementKey := .named (.declaration key object) key.role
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
    let validator := if key matches .named _ `statement then NativeLean.statementValidator else NativeLean.bodyValidator
    contribution (.mkSimple (toJson key).compress) {
      key, expected := .check validator, coverage := .dependencyClosure, prerequisites := deps }
  let formal : Contribution Translation := contribution `formal {
    key := .authored `P `formal, kind := .formalization, source := #[prose], target := #[proof] }
  let informal : Contribution Translation := contribution `informal {
    key := .authored `P `informal, kind := .informalization, source := #[proof], target := #[prose] }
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
  let run (input : Input) : IO (Work × Json) := do
    let r ← registry input
    let (data, _) := Frontier.capture r #[] ordinary {} {}

    let result ← IO.ofExcept (executeQuery (frontierFixture root data) ["frontier", "mixed", "--full"])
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
set_option verso.blueprint.standardPolicy true in
run_cmd liftTermElabM do
  let .ok snapshot ← Assessment.run | throwError "Could not capture typed policy control"
  let root := label "frontier-complete-parent"
  let helper : RealizationKey := ⟨label "frontier-helper", `blueprintFixtures, `lean, `statement⟩
  let assessment := snapshot.assessmentFor root
  let manifest := frontierFixture root snapshot.frontier (some assessment)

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
set_option verso.blueprint.standardPolicy true in
run_cmd liftTermElabM do
  let before ← getEnv
  let parent := label "frontier-demand-parent"
  let helper := label "frontier-demand-helper"
  let source : RealizationKey := ⟨parent, `blueprintFixtures, `verso, `statement⟩
  let parentStatement := { source with format := `lean }
  let helperStatement := { parentStatement with node := helper }
  let helperProof := { helperStatement with role := `proof }
  let object := ⟨Context.forSystem `lean `blueprintFixtures, (``frontierDemandHelper).toString⟩
  let proofCheck : RequirementKey := .named (.declaration helperProof object) `proof
  try
    for demands in #[#[UseDemand.statement], #[.complete], #[.statement, .complete], #[.complete, .statement]] do
      setEnv before
      let uses : Array AuthoredUse := demands.map fun demand => { source, target := .bare helper demand }
      let some _ ← Environment.contribute parent { uses } | throwError "Could not register the citations"
      let .ok snapshot ← Assessment.run | throwError "Could not capture the citation fixture"
      let (_, frontier, _) := snapshot.completionWithFrontier
      let #[edge] := frontier.uses.filter (·.source == source) | throwError "Expected one coalesced citation"
      let expected := if demands.contains .complete then UseDemand.complete else .statement
      unless edge.authoredSelector.demand == expected &&
          (snapshot.registry.resultFor (.realization helperStatement)).complete &&
          (snapshot.registry.resultForRequirement proofCheck).status == .pending &&
          (frontier.actions.any (·.action == .createTarget parentStatement)) == (expected == .statement) do
        throwError "Equal-authority coalescing changed the completion demand or offered premature work"

      let row (node : Name) := frontierNode node (some (snapshot.assessmentFor node))
      let query (nodes : Array PreviewManifest.NodeRow) : IO Json := do
        let manifest : ManifestFile := { nodes, frontier }
        let decoded ← IO.ofExcept (manifest.encode >>= fromJson? (α := ManifestFile))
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
  let snapshot : Assessment.Snapshot := .ofRegistry (← registry input)
  let query := VersoBlueprint.Vbp.Navigation.prepare { frontier := snapshot.completionWithFrontier.2.1 }
  let some routes := query.reachableActions? leanKey | throw (IO.userError "Missing the Lean endpoint")
  expect "An optional review remains reachable on a complete blueprint"
    (snapshot.completionIndex.progress.blueprint.complete && snapshot.registry.actionable.isEmpty &&
      routes.map (·.action) == #[.reviewCorrespondence relationReviewKey])

-- An unwritten proof can already be a prerequisite of a correspondence.
-- Reaching its requirement must expose creation without inventing a realization.
private def requestedProposition : Prop := True

open Lean Elab Command in
set_option verso.blueprint.standardPolicy false in
run_cmd liftTermElabM do
  let before ← getEnv
  try
    let a : RealizationKey := ⟨label "frontier-demand-parent", `blueprintFixtures, `verso, `statement⟩
    let b : RealizationKey := { a with node := label "frontier-demand-helper" }
    let proof := { a with format := `lean, role := `proof }
    let demand : RequirementKey := .named (.realization proof) `expectedProof
    let link : TranslationKey := .authored `blueprintFixtures `dependentReview
    let review : RequirementKey := .named (.translation link) `faithful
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

    let some routes := (VersoBlueprint.Vbp.Navigation.prepare manifest).reachableActions? b
      | throwError "Missing the review endpoint"
    let cli ← IO.ofExcept (executeQuery manifest ["frontier", "frontier-demand-helper"])
    let actions ← typedActions cli
    let reviewAction := Action.reviewCorrespondence review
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
set_option verso.blueprint.standardPolicy true in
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
      let requirement : RequirementKey := .named (.declaration helperBody object) role
      let some _ ← Environment.contribute parent { uses := #[{ source, target := .bare helper demand }] }
        | throwError "Could not register the native-only citation"
      let .ok snapshot ← Assessment.run | throwError "Could not capture the native-only citation"
      let (_, frontier, _) := snapshot.completionWithFrontier
      let #[edge] := frontier.uses.filter (·.source == source) | throwError "Expected one native-only citation"
      let some check := edge.citationChecks.find? (·.target == parentStatement)
        | throwError "Expected an exact check for the parent statement's policy destination"
      let blocked := role == `implementation || demand == .complete
      unless edge.selectedTargets == #[helperStatement] &&
          !frontier.relations.any (·.source.any (·.realization.node == helper)) &&
          (snapshot.registry.resultForRequirement requirement).status == .pending &&
          check.status == (if blocked then .pending else .complete) &&
          check.outstanding == (if blocked then #[helperBody] else #[]) do
        throwError "Wrong capture for {helperName} with demand {repr demand}: {repr check}"

      let row (node : Name) := frontierNode node (some (snapshot.assessmentFor node))
      for nodes in #[#[row parent], #[row parent, row helper]] do
        let manifest : ManifestFile := { nodes, frontier }
        let decoded ← IO.ofExcept (manifest.encode >>= fromJson? (α := ManifestFile))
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
                toJson role]) do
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
              (jsonField? e "key").isNone &&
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
set_option verso.blueprint.standardPolicy false in
run_cmd liftTermElabM do
  let before ← getEnv
  try
    Authoring.configureProject `blueprintFixtures
    let node := label "frontier-complete-parent"
    let statement : RealizationKey := ⟨node, `blueprintFixtures, `lean, `statement⟩
    let object := ⟨Context.forSystem `lean `blueprintFixtures, (``frontierCompleteParent).toString⟩
    let optionalAudit : RequirementKey := .named (.declaration statement object) `optionalAudit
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
  let native : RequirementKey := .named (.declaration helper object) `statement
  let link : TranslationKey := .authored `P `reviewBridge
  let claim : ClaimKey := ⟨link, `alignment⟩
  let helperModel : Contribution Realization := contribution `bridgeHelper {
    key := helper, context
    body := .materialized #[{ object, projection := .statement, required := #[native] }] #[] }
  for subject in #[Subject.translation link, .claim claim] do
    let review : RequirementKey := .named subject `review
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
    let (frontier, _) := Frontier.capture r #[] (({} : Std.HashSet RequirementKey).insert native) {} {}
    let manifest := frontierFixture source.node frontier
    let decoded ← IO.ofExcept (manifest.encode >>= fromJson? (α := ManifestFile))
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
  let (frontier, _) := Frontier.capture r #[] {} expanded.policyOverrides expanded.destinationRoles
  let manifest := frontierFixture source.node frontier (some { statement := some .complete })

  let result ← IO.ofExcept (executeQuery manifest ["frontier", "reverseRoot"])
  let backlog ← IO.ofExcept (executeQuery manifest ["prose-backlog"])
  let stats ← IO.ofExcept (executeQuery manifest ["stats"])
  expect "Reverse policy work belongs to the general frontier"
    ((← typedActions result) == #[.createTarget target])
  expect "Formalization backlog and census both exclude reverse policy work"
    (jsonArrayField? backlog "entries" == some #[] && jsonNatField? backlog "readyCount" == some 0 &&
      (jsonField? stats "ready" >>= (jsonNatField? · "createTarget")) == jsonNatField? backlog "readyCount")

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
  let (frontier, _) := Frontier.capture r edges {} expanded.policyOverrides expanded.destinationRoles

  let mkRow (node : Name) : Informal.PreviewManifest.NodeRow := {
    label := node
    bodyless := some { label := node, title := Informal.PreviewManifest.labelString node }
    assessment := some {} }
  let manifest : ManifestFile := { nodes := #[mkRow leafNode, mkRow rootNode], frontier := fixtureSnapshot frontier }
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
      (jsonField? stats "ready" >>= (jsonNatField? · "createTarget")) == some 1 &&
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
      (kind : Informal.Data.NodeKind := .definition) : IO (ManifestFile × Work) := do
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
    let (frontier, _) := Frontier.capture r edges {} expanded.policyOverrides expanded.destinationRoles

    let manifest : ManifestFile := {
      nodes := nodeSpecs.map fun (n, title) => {
        label := n
        bodyless := some { label := n, title }
        assessment := some {} }
      frontier := fixtureSnapshot frontier }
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
  let ldReq : RequirementKey := .named (.declaration ldLean ldObj) `statement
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
  let (mixedFrontier, _) := Frontier.capture mixedReg mixedEdges (({} : Std.HashSet RequirementKey).insert ldReq)
    mixedExpanded.policyOverrides mixedExpanded.destinationRoles

  let mixedManifest : ManifestFile := {
    nodes := #[
      { label := proseUser, bodyless := some { label := proseUser, title := "Prose user" }, assessment := some {} },
      { label := leanDep, bodyless := some { label := leanDep, title := "Lean dep" }, assessment := some {} }]
    frontier := fixtureSnapshot mixedFrontier }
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
  let cbLeanReq : RequirementKey := .named (.realization crossBLeanStmt) `complete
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
  let (crossFrontier, _) := Frontier.capture crossReg crossEdges {} crossExpanded.policyOverrides crossExpanded.destinationRoles

  let crossManifest : ManifestFile := {
    nodes := #[
      { label := crossA, bodyless := some { label := crossA, title := "Cross A" }, assessment := some {} },
      { label := crossB, bodyless := some { label := crossB, title := "Cross B" }, assessment := some {} },
      { label := crossC, bodyless := some { label := crossC, title := "Cross C" }, assessment := some {} }]
    frontier := fixtureSnapshot crossFrontier }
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
  let (splitFrontier, _) := Frontier.capture splitReg #[mkCite stProseProof splitDep sdProseStmt .statement] {}
    splitExpanded.policyOverrides splitExpanded.destinationRoles

  let splitManifest : ManifestFile := {
    nodes := #[
      { label := splitThm, bodyless := some { label := splitThm, title := "Split Theorem" }, assessment := some {} },
      { label := splitDep, bodyless := some { label := splitDep, title := "Split Dep" }, assessment := some {} }]
    frontier := fixtureSnapshot splitFrontier }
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
    frontier := fixtureSnapshot {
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
  unless mainHelp.contains "lake exe vbp serve [--site <dir>] [--port <n>]" &&
      mainHelp.contains "labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]" &&
      discoverHelp.contains "lake exe vbp discover" &&
      serveHelp.contains "lake exe vbp serve [--site <dir>] [--port <n>]" &&
      serveHelp.contains "--site <dir>" &&
      serveHelp.contains "--port <n>" &&
      queryHelp.contains "lake exe vbp query [--site <dir>] <selector>" &&
      queryHelp.contains "Query selectors:" &&
      queryHelp.contains "labels [--completion <state>] [--native-state <state>] [--owner <owner>] [--group <group>] [--tag <tag>] [--exclude-tag <tag>] [--kind <kind>]" do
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
    (["help", "discover"], "lake exe vbp discover"),
    (["help", "build"], "lake exe vbp build"),
    (["help", "serve"], "lake exe vbp serve [--site <dir>] [--port <n>]"),
    (["help", "query"], "Query selectors:")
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
    tags := #[{ id := "compiler" }, { id := "nat-add" }, { id := "unused-declared" }]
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
    frontier := fixtureSnapshot { actions := #[finishNative (label "actionable_thm") `proof] }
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
      (← queryLabels ["--tag", "nat-add", "--tag", "unused-declared"]).isEmpty &&
      (← queryLabels ["--exclude-tag", "unused-declared"]).size == 9 &&
      (← queryLabels ["--kind", "Lemma"]) == #["prose_lemma"] &&
      (← queryLabels ["--kind", "unknown"]) == #["bodyless_unknown_kind"] &&
      (← queryLabels ["--native-state", "prose-only", "--owner", "Alice", "--tag", "compiler", "--kind", "theorem"]) == #["prose_owned"] do
    throw <| IO.userError "Filtered labels query mismatch"
  for unknownTagArgs in [
    ["labels", "--tag", "missing-tag"],
    ["labels", "--tag", "nat-add", "--tag", "missing-tag"],
    ["labels", "--exclude-tag", "missing-tag"]
  ] do
    match executeQuery filteredLabelsManifest unknownTagArgs with
    | .ok json =>
      throw <| IO.userError s!"Expected unknown tag error for {unknownTagArgs}, got {json.compress}"
    | .error err =>
      unless err.contains "Unknown Blueprint tag 'missing-tag'" do
        throw <| IO.userError s!"Unexpected error for {unknownTagArgs}: {err}"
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
  unless VersoBlueprint.Vbp.querySelectorValueOptions "labels" ==
        ["--completion", "--native-state", "--owner", "--group", "--tag", "--exclude-tag", "--kind"] &&
      VersoBlueprint.Vbp.querySelectorValueOptions "work-queue" ==
        ["--action", "--completion", "--native-state", "--owner", "--group", "--tag", "--exclude-tag", "--kind"] &&
      (VersoBlueprint.Vbp.querySelectorValueOptions "prose-backlog").isEmpty &&
      (VersoBlueprint.Vbp.querySelectorValueOptions "stats").isEmpty do
    throw <| IO.userError "Unexpected querySelectorValueOptions metadata"
  -- Prefer explicit %doc targets. Otherwise inspect only the generator's import header.
  for (source, expected) in [
      ("import VersoBlueprint\nimport Blueprint\ndef main := blueprintMain\n", some "Blueprint"),
      ("import Foo.Blueprint\ndef main := blueprintMain\n", some "Foo.Blueprint"),
      ("import Blueprint\ndef main := blueprintMain (%doc Custom.Manual)\n", some "Custom.Manual"),
      ("import VersoBlueprint\ndef main := pure 0\n", none),
      ("module\npublic import Foo.Blueprint", some "Foo.Blueprint"),
      ("module\nmeta import all Bar.Blueprint", some "Bar.Blueprint"),
      ("module\npublic meta import Blueprint", some "Blueprint"),
      ("module\nimport all Pkg.Blueprint", some "Pkg.Blueprint"),
      ("module\npublic import Pkg.Blueprint\ndef main := blueprintMain (%doc Custom.Manual)", some "Custom.Manual"),
      ("/- old:\nimport Old.Blueprint\n-/\nimport New.Blueprint", some "New.Blueprint"),
      ("import A\n/-- usage\nimport Doc.Blueprint\n-/\ndef x := 1", none),
      ("import A import B.Blueprint", some "B.Blueprint"),
      ("import A.Blueprint\nimport", none)] do
    let actual ← VersoBlueprint.Vbp.Main.topLevelBlueprintModuleFromSource? source
    unless actual == expected do
      throw <| IO.userError s!"Expected {expected}, got {actual} for {source}"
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
    (VersoBlueprint.Vbp.Main.main ["query", "--site", missingRelSite.toString, "labels"])
  unless missingCheckCode == 1 &&
      missingCheckOut.contains s!"missing Blueprint manifest at {expectedRelManifest}" &&
      !missingCheckOut.contains doubledHtmlMulti &&
      missingCheckOut.contains "(resolved: " do
    throw <| IO.userError s!"Unexpected missing manifest error for html-multi site: code={missingCheckCode}, out={missingCheckOut}"
  IO.FS.withTempDir fun tmpDir => do
    let absMissingSite := tmpDir / "does-not-exist-vbp-abs-site"
    let expectedAbsManifest := absMissingSite / "html-multi" / "-verso-data" / Informal.PreviewManifest.manifestFilename
    let (absMissingOut, absMissingCode) ← IO.FS.withIsolatedStreams
      (VersoBlueprint.Vbp.Main.main ["query", "--site", absMissingSite.toString, "labels"])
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
    ["realizations", "--full", "--full"],
    ["realizations", "x", "--bogus"],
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
  let texts := #["", "∀ A, α\n"]
  let payloads := texts.map fun text => Informal.RealizationDocuments.Payload.mk (Informal.SHA256.text text) text
  let docs := payloads.map fun p => Informal.RealizationDocuments.Selection.mk
    s!"selection-{p.text.utf8ByteSize}" "notes.md" `markdown (some p.digest)
  let rendered := #[
    Informal.RealizationDocuments.Selection.mk "verso" "notes.verso" `verso none,
    Informal.RealizationDocuments.Selection.mk "native" "Notes.lean" `lean none]
  let account (format : Name) (selections : Array Informal.RealizationDocuments.Selection) :
      Informal.Frontier.RealizationRow := {
    key := ⟨label "--site", `P, format, `statement⟩, project := "P"

    system := if format == `lean then some `lean else none
    standing := .unassessed, documents := selections }
  let accounts := #[account `markdown docs] ++ rendered.map (fun d => account d.format #[d])
  let .ok (documentChunks, documentLocators) := Informal.RealizationDocuments.pack payloads
    | throw <| IO.userError "Document store rejected"
  let dashManifest : ManifestFile := {
    realizationDocuments := documentLocators
    frontier := fixtureSnapshot { realizations := accounts }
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
    IO.FS.writeFile (dataDir / Informal.PreviewManifest.manifestFilename) (← IO.ofExcept dashManifest.encode).compress
    -- The realizations query reads texts from the site's document store.
    IO.FS.createDirAll (dataDir / VersoBlueprint.realizationDocumentStore.directory)
    for chunk in documentChunks do
      IO.FS.writeFile (dataDir / VersoBlueprint.realizationDocumentStore.directory / chunk.chunkName) chunk.json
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
    for args in [["--", "--site"], ["--full", "--", "--site"], ["--", "--site", "--full"]] do
      let cliArgs := ["query", "realizations"] ++ args ++ ["--site", siteDir.toString]
      let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main cliArgs)
      let actual := do
        let root ← Json.parse out
        let node ← root.getObjVal? "realizations"
        let rows ← (node.getObjVal? "realizations").bind Json.getArr?
        rows.mapM (fun row => Json.getObjVal? row "documents")
      let expected := docs.zipWith (fun doc text =>
        let entry := (toJson doc).setObjVal! "byteCount" (toJson text.utf8ByteSize)
        if args.contains "--full" then entry.setObjVal! "text" (.str text) else entry) texts
      -- Even --full must omit text and byteCount when digest is null.
      let expectedRows := #[Json.arr expected] ++ rendered.map fun d =>
        Json.arr #[Json.mkObj [
          ("selection", toJson d.selection), ("name", toJson d.name),
          ("format", toJson d.format), ("digest", .null)]]
      unless code == 0 && actual.toOption == some expectedRows do
        throw <| IO.userError s!"CLI realizations failed for {cliArgs}: code={code}, out={out}"
    -- Queries that share one index each load only what they show. Listing the documents
    -- opens no chunk, and reading them opens each chunk once.
    let index := (← VersoBlueprint.Vbp.readManifestForSite siteDir).index
    let store := VersoBlueprint.realizationDocumentStore
    let run (args : List String) (keep : String → Bool := fun _ => true) :
        IO (Except String (Except VersoBlueprint.Vbp.MissingLabel Json) × Array String) := do
      let .ok (some plan) := VersoBlueprint.Vbp.parseQueryPlan args | throw <| IO.userError s!"No plan for {args}"
      let opened ← IO.mkRef #[]
      let load (entries : Array Informal.RealizationDocuments.DirectoryEntry) := do
        let texts : Std.HashMap String String ← store.load
          (fun json => return (← Informal.RealizationDocuments.readChunk json).records)
          (fun name => do opened.modify (·.push name); IO.FS.readFile (dataDir / store.directory / name))
          (entries.map Informal.RealizationDocuments.DirectoryEntry.toChunkLocator)
        return texts.filter fun digest _ => keep digest
      let result ← (plan.run index load).toBaseIO
      return (result.mapError toString, ← opened.get)
    let documents (json : Json) : Array Json := ((json.getObjVal? "realizations" >>= (·.getObjValAs? (Array Json) "realizations"))
      |>.toOption.getD #[]).flatMap fun row => (row.getObjValAs? (Array Json) "documents").toOption.getD #[]
    let sizes (json : Json) := (documents json).map fun d => (d.getObjValAs? Nat "byteCount").toOption
    let shown (json : Json) := (documents json).map fun d => (d.getObjValAs? String "text").toOption
    let sizeOf := texts.map (some ·.utf8ByteSize) ++ rendered.map fun _ => none
    let (.ok (.ok _), #[]) ← run ["status", "«--site»"] | throw <| IO.userError "Status must open no document chunk"
    let (.ok (.ok compact), #[]) ← run ["realizations", "--", "--site"]
      | throw <| IO.userError "A compact listing must open no document chunk"
    let (.ok (.ok full), opened) ← run ["realizations", "--full", "--", "--site"]
      | throw <| IO.userError "A full listing must follow a compact one on the same index"
    unless sizes compact == sizeOf && sizes full == sizeOf && (shown compact).all (·.isNone) &&
        shown full == texts.map some ++ rendered.map (fun _ => none) &&
        opened == documentChunks.map (·.chunkName) do
      throw <| IO.userError s!"Wrong documents: {compact.compress} then {full.compress}, opening {opened}"
    -- A label that is missing is an answer. A text that is missing is a failure.
    let (.ok (.error _), #[]) ← run ["realizations", "absent", "--full"]
      | throw <| IO.userError "An unknown label must be reported without reading documents"
    for text in texts do
      let digest := Informal.SHA256.text text
      let (.error message, _) ← run ["realizations", "--full", "--", "--site"] (· != digest)
        | throw <| IO.userError "A text that the store lacks must fail the query"
      unless message.contains digest do throw <| IO.userError s!"The failure must name the document: {message}"
    -- A literal `--` is a node label here. Quoting protects a label named `--site`.
    for (nodeArgs, expectedLabel) in [
      (["query", "--site", siteDir.toString, "node", "--"], "--"),
      (["query", "node", "--", "--site", siteDir.toString], "--"),
      (["query", "status", "«--site»", "--site", siteDir.toString], "--site")
    ] do
      let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main nodeArgs)
      let parsed := Json.parse out
      unless code == 0 &&
          parsed.toOption.any (fun j => (jsonField? j "error").isNone && jsonStringField? j "label" == some expectedLabel) do
        throw <| IO.userError s!"CLI lookup of '{expectedLabel}' failed for {nodeArgs}: code={code}, out={out}"
  -- Compact references must distinguish dot-colliding format/role pairs and distinct ObjectKey contexts.
  let rootKey : Informal.Realizations.RealizationKey := ⟨label "injective_root", `P, `verso, `statement⟩
  let ambigA : Informal.Realizations.RealizationKey := ⟨label "injective_dep", `P, `custom.lang, `proof⟩
  let ambigB : Informal.Realizations.RealizationKey := ⟨label "injective_dep", `P, `custom, `lang.proof⟩
  let objA : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `PkgA, "Shared.decl"⟩
  let objB : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `PkgB, "Shared.decl"⟩
  let reqA : Informal.Realizations.RequirementKey := .named (.declaration ambigA objA) `proof
  let reqB : Informal.Realizations.RequirementKey := .named (.declaration ambigA objB) `proof
  let injManifest : ManifestFile := {
    nodes := #[
      mkRow "injective_root" (some .theorem) none,
      mkRow "injective_dep" (some .theorem) none
    ]
    frontier := fixtureSnapshot {
      uses := #[
        { source := rootKey, authoredSelector := .exact ambigA, selectedTargets := #[ambigA],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular,
          defaultVisible := true },
        { source := rootKey, authoredSelector := .exact ambigB, selectedTargets := #[ambigB],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular,
          defaultVisible := true }
      ]
      requirements := #[
        { key := reqA, prerequisites := #[], status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true },
        { key := reqB, prerequisites := #[], status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true }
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
  let openReq : Informal.Realizations.RequirementKey := .named (.declaration openLean openObj) `proof
  let proseRow (key : Informal.Realizations.RealizationKey) : Informal.Frontier.RealizationRow :=
    { key, project := "P", standing := .unassessed }
  let leanRow (key : Informal.Realizations.RealizationKey) (standing : Informal.Validation.Standing) :
      Informal.Frontier.RealizationRow := { key, project := "P", system := some `lean, standing }
  let pruneManifest : ManifestFile := {
    nodes := #[
      mkRow "open_root" (some .theorem) none,
      mkRow "done_anc" (some .theorem) (some { statement := some .complete, proof := some .complete }),
      mkRow "open_anc" (some .theorem) (some { statement := some .complete, proof := some .unfinished }) ]
    frontier := fixtureSnapshot {
      realizations := #[proseRow openRootKey, proseRow doneProse, leanRow doneLean .complete, leanRow openLean .unfinished]
      uses := #[
        { source := openRootKey, authoredSelector := .exact doneProse, selectedTargets := #[doneProse],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true },
        { source := doneLean, authoredSelector := .exact openLean, selectedTargets := #[openLean],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      relations := #[
        { spec := .authored `P `done_formal .formalization #[doneProse] #[doneLean] none, standing := .complete, coverageResult := some { status := .complete } },
        { spec := .authored `P `open_review .correspondence #[openRootKey] #[openLean] none, standing := .awaitingReview, correspondenceResult := some { status := .pending } }
      ]
      requirements := #[
        { key := openReq, prerequisites := #[], status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true }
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
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "name")) == some "open_review") &&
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
  let proseReviewReq : Informal.Realizations.RequirementKey := .named (.realization proseReqAnc) `proseReview
  let proseReqManifest : ManifestFile := {
    nodes := #[mkRow "prose_req_root" (some .theorem) none,
      mkRow "prose_req_anc" (some .theorem) (some { statement := some .complete, proof := some .complete })]
    frontier := fixtureSnapshot {
      realizations := #[proseRow proseReqRoot, proseRow proseReqAnc]
      uses := #[
        { source := proseReqRoot, authoredSelector := .exact proseReqAnc, selectedTargets := #[proseReqAnc],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      requirements := #[
        { key := proseReviewReq, prerequisites := #[], status := .unassessed, localStatus := .unassessed, contract := .review "faithful" "Alice", ordinaryNative := false }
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
    nodes := #[mkRow "prose_req_root" (some .theorem) none,
      mkRow "prose_req_anc" (some .theorem) (some { statement := some .complete, proof := some .complete })]
    frontier := fixtureSnapshot {
      realizations := #[proseRow proseReqRoot, { proseRow proseReqAnc with
        issues := #[{ code := "content-unavailable", message := "Selected canonical source is empty." }] }]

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
  let offReqA : Informal.Realizations.RequirementKey := .named (.realization offA) `checked
  let offReqB : Informal.Realizations.RequirementKey := .named (.realization offB) `checked
  let offLink : Informal.Realizations.TranslationKey := .authored `P `offsite_corr
  let offLinkReq : Informal.Realizations.RequirementKey := .named (.translation offLink) `review
  let multiAnchorManifest : ManifestFile := {
    nodes := #[mkRow "multi_anchor_root" (some .theorem) none]
    frontier := fixtureSnapshot {
      realizations := #[proseRow revRoot]
      uses := #[
        { source := revRoot, authoredSelector := .exact offA, selectedTargets := #[offA],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true },
        { source := revRoot, authoredSelector := .exact offB, selectedTargets := #[offB],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      relations := #[
        { spec := .authored `P `offsite_corr .correspondence #[offA] #[offB] none }
      ]
      requirements := #[
        { key := offReqA, prerequisites := #[], status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := false },
        { key := offReqB, prerequisites := #[], status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := false },
        { key := offLinkReq, prerequisites := #[], status := .pending, localStatus := .pending, contract := .review "faithful" "Alice", ordinaryNative := false }
      ]
      actions := #[
        { action := .reviewCorrespondence offLinkReq, anchors := #[offA, offB] }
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
    frontier := fixtureSnapshot { multiAnchorManifest.frontier.toWork with
      uses := #[cite revRoot offA, cite proofRoot offB, cite proofRoot ambigA]
      requirements := multiAnchorManifest.frontier.requirements.push
        { key := reqA, prerequisites := #[], status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true }
      actions := multiAnchorManifest.frontier.actions.push
        { action := .finishNative reqA, anchors := #[ambigA] } } }
  let queryGoals := VersoBlueprint.Vbp.Navigation.prepare splitGoals
  let unknown := { revRoot with role := `unknown }
  unless (queryGoals.directUses? revRoot).any (fun uses => uses.flatMap (·.selectedTargets) == #[offA]) &&
      (queryGoals.directUses? proofRoot).any (fun uses => uses.flatMap (·.selectedTargets) == #[offB, ambigA]) &&
      (queryGoals.directUses? offA).any Array.isEmpty && (queryGoals.directUses? unknown).isNone &&
      (queryGoals.reachableActions? unknown).isNone do
    throw <| IO.userError "Direct uses must respect the exact root, including its role"
  let review := Informal.Frontier.Action.reviewCorrespondence offLinkReq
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
  -- A node-wide query must break equal-distance ties by structural key,
  -- independently of the order in which the roots enter the membership set.
  let first := (Informal.Realizations.canonical #[revRoot, proofRoot])[0]!
  for roots in [#[revRoot, proofRoot], #[proofRoot, revRoot]] do
    let site := { splitGoals with frontier := fixtureSnapshot { splitGoals.frontier.toWork with
      realizations := roots.map proseRow } }
    let full ← IO.ofExcept (executeQuery site ["frontier", "multi_anchor_root", "--full"])
    let some rows := jsonArrayField? full "nextActions" | throw <| IO.userError "Missing actions"
    let some route := rows.find? (fun row => jsonField? row "action" == some (toJson review))
      | throw <| IO.userError "Missing shared review"
    unless (jsonArrayField? route "path" >>= (·[0]?) >>= (jsonField? · "source")) ==
        some (toJson (VersoBlueprint.Vbp.Navigation.Vertex.realization first)) do
      throw <| IO.userError "Reordering realizations changed the shortest review path"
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
    frontier := fixtureSnapshot { multiAnchorManifest.frontier.toWork with actions := #[] }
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
    nodes := #[mkRow "multi_anchor_root" (some .theorem) none]
    frontier := fixtureSnapshot {
      realizations := #[proseRow revRoot]
      uses := #[
        { source := revRoot, authoredSelector := .exact offA, selectedTargets := #[offA],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true },
        { source := revRoot, authoredSelector := .exact offB, selectedTargets := #[offB],
          edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true }
      ]
      relations := #[
        { spec := .authored `P `offsite_corr .correspondence #[offA] #[offB] none, standing := .unassessed }
      ]
      requirements := #[
        { key := offReqA, prerequisites := #[], status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := false },
        { key := offReqB, prerequisites := #[], status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := false }
      ]
    }
  }
  let unassessedCorrPartial : ManifestFile := {
    unassessedCorrOffsite with
    nodes := unassessedCorrOffsite.nodes.push (mkRow "offsite_anchor_a" (some .theorem) none)
    frontier := fixtureSnapshot { unassessedCorrOffsite.frontier.toWork with realizations := #[proseRow revRoot, leanRow offA .complete] }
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
          rows.size == 1 && (if layoutName == "both-offsite" then
            (rows[0]?.bind (jsonField? · "key")) == some (toJson offLink)
          else (rows[0]?.bind (jsonStringField? · "name")) == some "offsite_corr")) &&
        (jsonArrayField? resFull "relations").any (fun rows =>
          rows.size == 1 && (rows[0]?.bind (jsonField? · "key")) == some (toJson offLink)) &&
        (jsonField? res "counts" >>= (jsonNatField? · "omittedCompletedAncestors")) == some 0 &&
        (jsonField? res "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 0 do
      throw <| IO.userError s!"Unassessed correspondence ({layoutName}) lost endpoints or relation: compact={res.compress}\nfull={resFull.compress}"
  -- Completed off-site correspondence: omitted in compact mode (`omittedCompletedRelations == 1`),
  -- emitted with its captured key and standing under `--full`.
  let completeCorrOffsite : ManifestFile := {
    unassessedCorrOffsite with
    frontier := fixtureSnapshot {
      unassessedCorrOffsite.frontier with
      relations := #[
        { spec := .authored `P `offsite_corr .correspondence #[offA] #[offB] none, standing := .complete }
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
        (rows[0]?.bind (jsonField? · "key")) == some (toJson offLink) &&
        (rows[0]?.bind (jsonStringField? · "standing")) == some "complete") &&
      (jsonField? completeOffFull "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 0 do
    throw <| IO.userError s!"Completed off-site correspondence compact/--full mismatch: compact={completeOffCompact.compress}\nfull={completeOffFull.compress}"
  -- Regression 2c: a root requirement whose prerequisite is a pending review of an off-site
  -- correspondence (with NO endpoint citation) still emits both the relation and `reviewCorrespondence` action once.
  let prereqRootReq : Informal.Realizations.RequirementKey := .named (.realization revRoot) `rootCheck
  let prereqOffReviewManifest : ManifestFile := {
    nodes := #[mkRow "multi_anchor_root" (some .theorem) none]
    frontier := fixtureSnapshot {
      realizations := #[proseRow revRoot]
      relations := #[
        { spec := .authored `P `offsite_corr .correspondence #[offA] #[offB] none, standing := .awaitingReview }
      ]
      requirements := #[
        { key := prereqRootReq, prerequisites := #[offLinkReq], status := .blocked, localStatus := .complete, contract := .review "faithful" "Alice", ordinaryNative := false },
        { key := offLinkReq, prerequisites := #[], status := .pending, localStatus := .pending, contract := .review "faithful" "Alice", ordinaryNative := false }
      ]
      actions := #[
        { action := .reviewCorrespondence offLinkReq, anchors := #[offA, offB] }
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
        rows.size == 1 && (rows[0]?.bind (jsonField? · "key")) == some (toJson offLink)) &&
      (jsonArrayField? prereqCompact "nextActions").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "kind")) == some "review-correspondence") &&
      (jsonArrayField? prereqFull "relations").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonField? · "key")) == some (toJson offLink)) &&
      (jsonArrayField? prereqFull "nextActions").any (fun rows =>
        rows.size == 1 && (rows[0]?.bind (jsonStringField? · "kind")) == some "review-correspondence") do
    throw <| IO.userError s!"Uncited off-site review prerequisite lost relation or action: compact={prereqCompact.compress}\nfull={prereqFull.compress}"
  -- An endpoint can be reached solely through a prerequisite, without a
  -- citation or a visit to the endpoint's realization vertex.
  let viaEndpoint : ManifestFile := {
    nodes := prereqOffReviewManifest.nodes
    frontier := fixtureSnapshot {
      relations := completeCorrOffsite.frontier.relations
      requirements := #[
        { key := prereqRootReq, prerequisites := #[offReqA], status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := false },
        { key := offReqA, prerequisites := #[], status := .complete, localStatus := .complete, contract := .check "lean", ordinaryNative := false },
        -- Same subject, outside the selected contract. Its status must not
        -- override the captured standing just because the link has no card.
        { key := .named (.translation offLink) `optionalAudit, prerequisites := #[], status := .pending, localStatus := .pending, contract := .review "faithful" "Alice" }
      ]
    }
  }
  let .ok viaFull := executeQuery viaEndpoint ["frontier", "multi_anchor_root", "--full"]
    | throw <| IO.userError "Failed to query an endpoint reached by a prerequisite"
  let .ok viaCompact := executeQuery viaEndpoint ["frontier", "multi_anchor_root"]
    | throw <| IO.userError "Failed to query compact frontier via an endpoint prerequisite"
  unless (jsonArrayField? viaFull "relations").any (fun rows =>
      rows.map (jsonField? · "key") == #[some (toJson offLink)]) &&
      (jsonField? viaCompact "counts" >>= (jsonNatField? · "omittedCompletedRelations")) == some 1 do
    throw <| IO.userError "Lost the relation incident to a prerequisite's realization"
  -- Regression 3: depth-8 vs depth-80 settled chain and completed root links stay O(1) in compact mode.
  let buildChainManifest (depth : Nat) : ManifestFile := Id.run do
    let rootL := label "chain_root"
    let rootK : Informal.Realizations.RealizationKey := ⟨rootL, `P, `lean, `statement⟩
    let rootProse : Informal.Realizations.RealizationKey := ⟨rootL, `P, `verso, `statement⟩
    let rootCorrLink : Informal.Frontier.RelationIncidence := {
      spec := .authored `P `root_corr .correspondence #[rootProse] #[rootK] none
      standing := .complete, coverageResult := some { status := .complete }, correspondenceResult := some { status := .complete }
      claims := #[{ name := `alignment, interpretation := "Same statement", standing := .complete }] }
    let mut nodes := #[mkRow "chain_root" (some .theorem) (some { statement := some .waiting })]
    let mut models := #[{ proseRow rootProse with standing := .linked }, leanRow rootK .complete]

    let mut uses : Array Informal.Frontier.UseEdge := #[]
    let mut prevKey := rootK
    for i in [1:depth] do
      let nm := s!"chain_done_{i}"
      let k : Informal.Realizations.RealizationKey := ⟨label nm, `P, `lean, `statement⟩
      nodes := nodes.push (mkRow nm (some .theorem) (some { statement := some .complete }))
      models := models.push (leanRow k .complete)

      uses := uses.push {
        source := prevKey, authoredSelector := .exact k, selectedTargets := #[k],
        edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true
      }
      prevKey := k
    let openLeafK : Informal.Realizations.RealizationKey := ⟨label "chain_open_leaf", `P, `lean, `proof⟩
    let openLeafObj : Informal.Realizations.ObjectKey := ⟨Informal.Realizations.Context.forSystem `lean `P, "Chain.openLeaf"⟩
    let openLeafReq : Informal.Realizations.RequirementKey := .named (.declaration openLeafK openLeafObj) `proof
    nodes := nodes.push (mkRow "chain_open_leaf" (some .theorem) (some { statement := some .complete, proof := some .unfinished }))
    models := models.push (leanRow openLeafK .unfinished)

    uses := uses.push {
      source := prevKey, authoredSelector := .exact openLeafK, selectedTargets := #[openLeafK],
      edgePurpose := .citation, resolutionOutcome := {}, origin := .manual, intent := .regular, defaultVisible := true
    }
    return {
      nodes
      frontier := fixtureSnapshot {
        uses, realizations := models, relations := #[rootCorrLink]
        requirements := #[{ key := openLeafReq, prerequisites := #[], status := .pending, localStatus := .pending, contract := .check "lean", ordinaryNative := true }]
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
      key := .named (.realization proof) `editorialReview
      expected := .review `editorial `reviewer }] }
  Verso.VersoBlueprintTests.Blueprint.Support.stageSameSpelledProofReviews (label "query-reviews")
  Verso.VersoBlueprintTests.Blueprint.Support.stageProofCoverageReview (label "query-quarantined")

set_option verso.blueprint.externalCode.strictResolve false in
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
Its only request is unresolved.
:::
:::::::

open Verso Genre Manual Informal VersoBlueprintTests.Blueprint.Support in
#eval withDefaultFormalizationModel fun nativeEvidenceModel => do
  let plain := nativeEvidenceDoc.toPart
  let graphed := { plain with subParts := plain.subParts ++ catalogGraphDoc.toPart.subParts }
  for doc in #[plain, graphed] do
    let site ← freshVbpFixtureRoot
    let config : RenderConfig := { destination := site, emitHtmlSingle := .no, features := {} }
    let (messages, code) ← IO.FS.withIsolatedStreams <|
      Informal.buildSite (.standalone nativeEvidenceModel) doc [] (by exact extension_impls%) (config := config)
    unless code == 0 do throw <| IO.userError s!"Could not generate the native evidence fixture: {messages}"
    let manifest ← VersoBlueprint.Vbp.readManifestForSite site
    let readCard (node : String) (role : Name) (standing : Validation.Standing) := do
      let some card := (manifest.findNodeRow? node).bind fun row =>
        (manifest.realizationIndex.node row.label).realizations.find? (fun card =>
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
    let some twoCauseReq := waiting.requirements.find? (fun row => row.ref.key matches .named _ `proof)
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
    unless frontier.requirements.any (fun row => row.key == .named (.realization complete.key) `editorialReview &&
        row.status == .pending) &&
        frontier.requirements.any (fun row =>
          row.ordinaryNative && row.key.subject.realization? == some holey.key && row.status == .blocked) &&
        holey.requirements.any (fun req => req.name == "proof" && req.localStatus != .complete) do
      throw <| IO.userError "CLI fixture lost the editorial review or the failed local proof check"
    let missingMember := "No.Such.R3Member"
    let missingSingle := "No.Such.R3Single"
    let #[checkedDecl] := complete.declarations
      | throw <| IO.userError "Expected exactly one declared name on the complete proof card"
    let reportsMissing (key : Realizations.RealizationKey) (name : String) :=
      frontier.sourceDiagnostics.any fun row =>
        row.node == key.node && row.diagnostic.code == Realizations.DiagnosticCode.missingDeclaration &&
          row.diagnostic.subject == name
    unless mixed.declarations == #[checkedDecl] && single.declarations.isEmpty &&
        reportsMissing mixed.key missingMember && reportsMissing single.key missingSingle &&
        mixed.reasons.any (·.code == Realizations.DiagnosticCode.missingDeclaration) &&
        single.reasons.any (·.code == Realizations.DiagnosticCode.missingDeclaration) &&
        wrong.requirements.any (fun req => req.name == "expectedProof" && req.localStatus != .complete) do
      throw <| IO.userError "Native evidence fixture lost the missing declarations or failed expectation"
    let cli (command : List String → IO UInt32) (args : List String) :=
      IO.FS.withIsolatedStreams (command (["--site", site.toString] ++ args))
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
    unless hopCode == 0 && explanations.any (fun why => why.subject == hop.slug &&
        why.causes.map (·.ref.node) == #["query-offsite-gap"] &&
        why.start.map (·.node) == some "query-offsite-gap") do
      throw <| IO.userError s!"CLI did not retain the final off-site cause: {hopOut}"

section LabelAddressContract

set_option verso.blueprint.project "LabelAddressFixture"
set_option verso.blueprint.standardPolicy true

open Verso Genre Manual Informal in
#docs (Manual) labelAddressDoc "Label Addressing Fixture" :=
:::::::
:::group "group:addr"
Label Address Group.
:::
:::definition "def:showcase.base" (parent := "group:addr")
Base punctuated definition.
:::
:::theorem "def:showcase.ready" (parent := "group:addr") (uses := "def:showcase.base")
Ready theorem citing a punctuated label.
:::
:::definition "Foo.Bar" (parent := "group:addr")
Flat dotted label.
:::
:::definition "012" (parent := "group:addr")
Numeric-looking label.
:::
:::definition "plain" (parent := "group:addr")
Plain identifier label.
:::
:::::::

open Verso Genre Manual Informal VersoBlueprintTests.Blueprint.Support in
#eval withCapturedModel fun labelAddressModel => do
  let site ← freshVbpFixtureRoot
  let config : RenderConfig := { destination := site, emitHtmlSingle := .no, features := {} }
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    Informal.buildSite (.standalone labelAddressModel) labelAddressDoc.toPart []
      (by exact extension_impls%) (config := config)
  unless code == 0 do
    throw <| IO.userError s!"Could not generate label-addressing fixture: {messages}"
  let manifest ← VersoBlueprint.Vbp.readManifestForSite site
  let index := manifest.index
  -- Verify unified lookup contract across Index.findNodeRow?, File.findNodeRow?, and File.findPrimaryQueryableEntry?
  for (pub, canon) in #[
      ("def:showcase.base", "«def:showcase.base»"),
      ("def:showcase.ready", "«def:showcase.ready»"),
      ("Foo.Bar", "«Foo.Bar»"),
      ("012", "«012»"),
      ("plain", "plain")] do
    let some idxPub := index.findNodeRow? pub
      | throw <| IO.userError s!"Index.findNodeRow? missed public label {pub}"
    let some idxCanon := index.findNodeRow? canon
      | throw <| IO.userError s!"Index.findNodeRow? missed canonical label {canon}"
    let some filePub := manifest.findNodeRow? pub
      | throw <| IO.userError s!"File.findNodeRow? missed public label {pub}"
    let some fileCanon := manifest.findNodeRow? canon
      | throw <| IO.userError s!"File.findNodeRow? missed canonical label {canon}"
    let some entryPub := manifest.findPrimaryQueryableEntry? pub
      | throw <| IO.userError s!"File.findPrimaryQueryableEntry? missed public label {pub}"
    let some entryCanon := manifest.findPrimaryQueryableEntry? canon
      | throw <| IO.userError s!"File.findPrimaryQueryableEntry? missed canonical label {canon}"
    unless idxPub.label == idxCanon.label && filePub.label == idxPub.label &&
        fileCanon.label == idxPub.label && entryPub.key == entryCanon.key &&
        entryPub.label == idxPub.label do
      throw <| IO.userError s!"Lookup entry points disagreed on {pub} vs {canon}"
  -- Non-canonical over-quoting and malformed names must be rejected by all three entry points.
  for bad in #["«plain»", "««x»»", "missing-label"] do
    unless (index.findNodeRow? bad).isNone && (manifest.findNodeRow? bad).isNone &&
        (manifest.findPrimaryQueryableEntry? bad).isNone do
      throw <| IO.userError s!"Lookup unexpectedly accepted rejected/missing input {bad}"
  -- Read a structural target directly from a #641 frontier result and Navigation query.
  let nav := VersoBlueprint.Vbp.Navigation.prepare manifest
  let some readyRow := manifest.findNodeRow? "def:showcase.ready"
    | throw <| IO.userError "Missing def:showcase.ready node row"
  let some readyKey := (manifest.realizationIndex.node readyRow.label).realizations[0]?.map (·.key)
    | throw <| IO.userError "Missing realization key on def:showcase.ready"
  let some directUses := nav.directUses? readyKey
    | throw <| IO.userError s!"Navigation.directUses? missed {repr readyKey}"
  let some baseTarget := directUses[0]?.bind (·.selectedTargets[0]?)
    | throw <| IO.userError s!"Navigation.directUses? missed def:showcase.base target on {repr readyKey}"
  let structuralTargetNode := match toJson baseTarget.node with
    | .str s => s
    | other => other.compress
  unless structuralTargetNode == "«def:showcase.base»" do
    throw <| IO.userError s!"Expected structural Name JSON «def:showcase.base», got {structuralTargetNode}"
  -- Verify frontier --full exposes both public dependency.label and canonical realization.key.node.
  let .ok (.ok frFullJson) := executeQueryResult manifest ["frontier", "def:showcase.ready", "--full"]
    | throw <| IO.userError "frontier --full failed"
  let some deps := jsonArrayField? frFullJson "dependencies"
    | throw <| IO.userError "frontier --full missing dependencies"
  let some baseDep := deps.find? (fun d => jsonStringField? d "label" == some "def:showcase.base")
    | throw <| IO.userError s!"frontier --full missing def:showcase.base dependency: {frFullJson.compress}"
  let depStructNode :=
    (baseDep.getObjVal? "realization" >>= (·.getObjVal? "key") >>= (·.getObjValAs? String "node")).toOption
  unless depStructNode == some "«def:showcase.base»" do
    throw <| IO.userError s!"frontier --full lost canonical RealizationKey.node: {repr depStructNode}"
  -- Exercise all nine node selectors (+ frontier --full) via pure query plans on the single loaded manifest.
  let nodeSelectors : Array (String → List String) := #[
    fun l => ["node", l],
    fun l => ["node-compact", l],
    fun l => ["status", l],
    fun l => ["frontier", l],
    fun l => ["frontier", l, "--full"],
    fun l => ["realizations", l],
    fun l => ["why-not-complete", l],
    fun l => ["uses", l],
    fun l => ["used-by", l],
    fun l => ["group", l]
  ]
  for (pub, canon) in #[
      ("def:showcase.base", structuralTargetNode),
      ("def:showcase.ready", "«def:showcase.ready»"),
      ("Foo.Bar", "«Foo.Bar»"),
      ("012", "«012»"),
      ("plain", "plain")] do
    for mkArgs in nodeSelectors do
      match ← executeSiteQueryResult site manifest (mkArgs pub), ← executeSiteQueryResult site manifest (mkArgs canon) with
      | .ok (.ok pubJson), .ok (.ok canonJson) =>
          unless pubJson.compress == canonJson.compress do
            throw <| IO.userError s!"Selector {mkArgs pub} disagreed with {mkArgs canon}"
          unless jsonStringField? canonJson "label" == some pub do
            throw <| IO.userError
              s!"Selector {mkArgs canon} did not echo public label {pub}: {canonJson.compress}"
      | _, _ =>
          throw <| IO.userError s!"Selector {mkArgs pub} / {mkArgs canon} failed unexpectedly"
  -- Unknown labels, over-quoting, and malformed names must yield typed MissingLabel across all selectors.
  for bad in #["missing-label", "«plain»", "««x»»"] do
    for mkArgs in nodeSelectors do
      match ← executeSiteQueryResult site manifest (mkArgs bad) with
      | .ok (.error missing) =>
          unless missing == { label := bad } && jsonHasApiStability missing.toJson &&
              jsonStringField? missing.toJson "error" == some "unknown-label" &&
              jsonStringField? missing.toJson "label" == some bad do
            throw <| IO.userError s!"Malformed MissingLabel payload for {mkArgs bad}: {missing.toJson.compress}"
      | _ =>
          throw <| IO.userError s!"Expected typed MissingLabel for {mkArgs bad}"
  -- Exercise Main.query exit codes (0 ok, 1 unknown-label JSON, 2 parse error) without repeating the matrix.
  let cli (args : List String) :=
    IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.query (["--site", site.toString] ++ args))
  let (okOut, okCode) ← cli ["status", structuralTargetNode]
  let okJson ← IO.ofExcept (Json.parse okOut)
  unless okCode == 0 && jsonStringField? okJson "label" == some "def:showcase.base" do
    throw <| IO.userError s!"Expected exit 0 for canonical status query, got rc={okCode} out={okOut}"
  let (missOut, missCode) ← cli ["status", "«plain»"]
  let missJson ← IO.ofExcept (Json.parse missOut)
  unless missCode == 1 && jsonHasApiStability missJson &&
      jsonStringField? missJson "error" == some "unknown-label" &&
      jsonStringField? missJson "label" == some "«plain»" do
    throw <| IO.userError s!"Expected exit 1 + unknown-label JSON for «plain», got rc={missCode} out={missOut}"
  let (_, badUsageCode) ← cli ["bogus"]
  unless badUsageCode == 2 do
    throw <| IO.userError s!"Expected exit 2 for unknown selector, got {badUsageCode}"
  -- Independent hierarchical producer (`Foo.Bar`): "Foo.Bar" resolves across all 9 selectors; "«Foo.Bar»" is rejected.
  let hierLabel : Name := Name.str `Foo "Bar"
  let hierManifest : ManifestFile := withNodeRows {
    previews := #[{
      key := Informal.PreviewCache.statementKey hierLabel
      targetKind := .block
      label := hierLabel
      facet := .statement
      kind := some .theorem
      title := "Hierarchical Theorem"
    }]
  }
  let hierIndex := hierManifest.index
  unless (hierIndex.findNodeRow? "Foo.Bar").map (·.label) == some hierLabel &&
      (hierManifest.findNodeRow? "Foo.Bar").map (·.label) == some hierLabel &&
      (hierManifest.findPrimaryQueryableEntry? "Foo.Bar").map (·.label) == some hierLabel &&
      (hierIndex.findNodeRow? "«Foo.Bar»").isNone &&
      (hierManifest.findNodeRow? "«Foo.Bar»").isNone &&
      (hierManifest.findPrimaryQueryableEntry? "«Foo.Bar»").isNone do
    throw <| IO.userError "Hierarchical Name lookup aliased flat quoted spelling or missed Foo.Bar"
  for mkArgs in nodeSelectors do
    match executeQueryResult hierManifest (mkArgs "Foo.Bar"),
          executeQueryResult hierManifest (mkArgs "«Foo.Bar»") with
    | .ok (.ok json), .ok (.error missing) =>
        unless jsonStringField? json "label" == some "Foo.Bar" && missing == { label := "«Foo.Bar»" } do
          throw <| IO.userError s!"Hierarchical query {mkArgs "Foo.Bar"} disagreed on spelling or MissingLabel"
    | _, _ =>
        throw <| IO.userError s!"Unexpected hierarchical query results for {mkArgs "Foo.Bar"}"
  -- Literal "[anonymous]" simple name must resolve via both public and canonical spellings without hitting Name.anonymous.
  let anonLiteral : Name := Name.mkSimple "[anonymous]"
  let anonManifest : ManifestFile := withNodeRows {
    previews := #[{
      key := Informal.PreviewCache.statementKey anonLiteral
      targetKind := .block
      label := anonLiteral
      facet := .statement
      kind := some .definition
      title := "Literal Anonymous"
    }]
  }
  let anonIndex := anonManifest.index
  unless (anonIndex.findNodeRow? "[anonymous]").map (·.label) == some anonLiteral &&
      (anonIndex.findNodeRow? "«[anonymous]»").map (·.label) == some anonLiteral &&
      (anonManifest.findNodeRow? "[anonymous]").map (·.label) == some anonLiteral &&
      (anonManifest.findNodeRow? "«[anonymous]»").map (·.label) == some anonLiteral &&
      (anonManifest.findPrimaryQueryableEntry? "[anonymous]").map (·.label) == some anonLiteral &&
      (anonManifest.findPrimaryQueryableEntry? "«[anonymous]»").map (·.label) == some anonLiteral do
    throw <| IO.userError "Literal [anonymous] simple-name lookup failed"

end LabelAddressContract

section LakeLayoutDiscoveryContract

open System VersoBlueprint.LakeWorkspace

#eval show IO Unit from do
  let sysroot : FilePath := "/opt/lean-4.37.1"
  let separateHome : FilePath := "/opt/lake-custom"
  -- 1. `LAKE_HOME` precedence and co-located fallback.
  unless resolveLakeInstallChoice? sysroot (some sysroot.toString) false false ==
      some (.colocated sysroot) do
    throw <| IO.userError "LAKE_HOME == sysroot must resolve as colocated"
  unless resolveLakeInstallChoice? sysroot (some separateHome.toString) true true ==
      some (.separate separateHome) do
    throw <| IO.userError "Explicit separate LAKE_HOME must win over colocated binaries"
  unless resolveLakeInstallChoice? sysroot none true false == some (.colocated sysroot) &&
      resolveLakeInstallChoice? sysroot none false true == some (.colocated sysroot) &&
      (resolveLakeInstallChoice? sysroot none false false).isNone do
    throw <| IO.userError "Colocated Lake fallback did not match expected presence checks"
  -- 2. Platform shared-library paths (including Lake 4.37.1 Windows `Lake.dll`).
  unless lakeSharedLibPath (.colocated sysroot) (isWindows := true) (isOSX := false) ==
      sysroot / "bin" / "libLake_shared.dll" do
    throw <| IO.userError "Windows colocated Lake shared lib path mismatch"
  unless lakeSharedLibPath (.separate separateHome) (isWindows := true) (isOSX := false) ==
      separateHome / ".lake" / "build" / "lib" / "lean" / "Lake.dll" do
    throw <| IO.userError "Windows separate LAKE_HOME must use Lake.dll, not libLake.dll"
  unless lakeSharedLibPath (.colocated sysroot) (isWindows := false) (isOSX := true) ==
      sysroot / "lib" / "lean" / "libLake_shared.dylib" &&
      lakeSharedLibPath (.separate separateHome) (isWindows := false) (isOSX := true) ==
      separateHome / ".lake" / "build" / "lib" / "lean" / "libLake.dylib" do
    throw <| IO.userError "macOS Lake shared lib path mismatch"
  unless lakeSharedLibPath (.colocated sysroot) (isWindows := false) (isOSX := false) ==
      sysroot / "lib" / "lean" / "libLake_shared.so" &&
      lakeSharedLibPath (.separate separateHome) (isWindows := false) (isOSX := false) ==
      separateHome / ".lake" / "build" / "lib" / "lean" / "libLake.so" do
    throw <| IO.userError "Linux Lake shared lib path mismatch"
  -- 3. `LEAN_SYSROOT` / `LEAN` / fallback precedence.
  let envWin ← findLeanSysrootWith? (some "/env/sysroot") (some "")
    (fun _ => pure (some "/probe/ignored")) (pure (some "/fallback/ignored"))
  unless envWin == some (FilePath.mk "/env/sysroot") do
    throw <| IO.userError "LEAN_SYSROOT must take precedence over LEAN and fallback"
  let disabled ← findLeanSysrootWith? none (some "   ")
    (fun _ => pure (some "/probe/ignored")) (pure (some "/fallback/ignored"))
  unless disabled.isNone do
    throw <| IO.userError "Empty/whitespace LEAN must disable Lean lookup"
  let probedRef ← IO.mkRef ""
  let customLean ← findLeanSysrootWith? none (some "/custom/bin/lean")
    (fun cmd => do probedRef.set cmd; pure (some "/custom/sysroot"))
    (pure (some "/fallback/ignored"))
  unless customLean == some (FilePath.mk "/custom/sysroot") && (← probedRef.get) == "/custom/bin/lean" do
    throw <| IO.userError "Explicit LEAN binary was not forwarded to sysroot probe"
  let fallback ← findLeanSysrootWith? none none
    (fun _ => throw <| IO.userError "probe failed")
    (pure (some "/app/parent"))
  unless fallback == some (FilePath.mk "/app/parent") do
    throw <| IO.userError "Failed sysroot probe did not fall back to appDir parent"
  -- 4. End-to-end `ReadConfig.lean` custom layout discovery and ambiguous-owner provenance failure.
  IO.FS.withTempDir fun dir => do
    let wsA := dir / "ws-a"
    let customLibA := wsA / "custom-build" / "custom-lib"
    let oleanA := customLibA / "Pkg" / "Mod.olean"
    IO.FS.createDirAll (customLibA / "Pkg")
    IO.FS.writeFile (wsA / "lakefile.toml")
      "name = \"ws_a\"\nbuildDir = \"custom-build\"\nleanLibDir = \"custom-lib\"\n"
    IO.FS.writeFile oleanA ""
    let canonWsA ← IO.FS.realPath wsA
    let ownerA? ← resolveOwnerFromOLean? [wsA] oleanA `Pkg.Mod
    unless ownerA? == some (some canonWsA) do
      throw <| IO.userError s!"Custom lakefile.toml layout should resolve to {canonWsA}, got {repr ownerA?}"
    -- Ambiguous custom library dir shared by two workspaces must fail provenance closed (`some none`).
    let sharedA := dir / "shared-a"
    let sharedB := dir / "shared-b"
    let sharedLib := dir / "shared-build" / "lean"
    let sharedOlean := sharedLib / "Pkg" / "Mod.olean"
    IO.FS.createDirAll sharedA
    IO.FS.createDirAll sharedB
    IO.FS.createDirAll (sharedLib / "Pkg")
    IO.FS.writeFile (sharedA / "lakefile.toml")
      "name = \"shared_a\"\nbuildDir = \"../shared-build\"\nleanLibDir = \"lean\"\n"
    IO.FS.writeFile (sharedB / "lakefile.toml")
      "name = \"shared_b\"\nbuildDir = \"../shared-build\"\nleanLibDir = \"lean\"\n"
    IO.FS.writeFile sharedOlean ""
    let ambig? ← resolveOwnerFromOLean? [sharedA, sharedB] sharedOlean `Pkg.Mod
    unless ambig? == some none do
      throw <| IO.userError s!"Ambiguous custom lib dir must fail provenance closed as `some none`, got {repr ambig?}"

end LakeLayoutDiscoveryContract

section StatsAndWorkQueueFilters

private def mkTrackedEntry (node : String) (kind : Informal.Data.NodeKind)
    (tags : Array String) (owner? : Option (Name × String) := none)
    (parent? : Option Name := none) : Informal.PreviewManifest.Entry := {
  key := Informal.PreviewCache.statementKey (label node)
  targetKind := .block
  label := label node
  facet := .statement
  kind := some kind
  title := s!"Title {node}"
  owner := owner?.map Prod.fst
  ownerDisplayName := owner?.map Prod.snd
  parent := parent?
  tags
}

private def mkTrackedRow (node : String)
    (assessment : Option Informal.Validation.NodeAssessment)
    (completion : Option Informal.Realizations.Assessment.Completion.Counts) :
    Informal.PreviewManifest.NodeRow := {
  label := label node
  assessment
  completion
  primaryKey := some (Informal.PreviewCache.statementKey (label node))
}

#eval show IO Unit from do
  -- Build a manifest exercising:
  -- 1. `n_complete`: complete, tagged `count-steps` & `shared`, owner Alice, group grp_core
  -- 2. `n_native`: native-actionable proof stub, tagged `Count-Steps` (mixed case), `shared`, dup `count-steps`, owner Alice, group grp_core
  -- 3. `n_refuted`: native-actionable stub, tagged `count-steps` & `refuted`, owner Bob
  -- 4. `n_prose_ready`: prose-only incomplete node with ready Lean `createTarget`, tagged `count-steps` & `count-passes`, owner Bob, group grp_core
  -- 5. `n_prose_blocked`: prose-only incomplete node with NO ready `createTarget`, tagged `count-passes`
  -- 6. `n_both`: BOTH native-actionable AND ready Lean `createTarget`, tagged `count-both`
  -- 7. `n_unassessed`: unassessed node (`total = 0`), tagged `count-steps`
  -- 8. `n_uncaptured`: uncaptured node (`completion = none`), tagged `count-uncaptured`
  let completeAssessment : Informal.Validation.NodeAssessment := {
    statement := some .complete, proof := some .complete }
  let unfinishedProofAssessment : Informal.Validation.NodeAssessment := {
    statement := some .complete, proof := some .unfinished }
  let proseOnlyAssessment : Informal.Validation.NodeAssessment := {}
  let nativeReq (node : String) (role : Name) : Informal.Realizations.RequirementKey :=
    let rk : Informal.Realizations.RealizationKey := ⟨label node, `P, `lean, role⟩
    .named (.declaration rk ⟨.forSystem `lean `P, s!"P.{node}"⟩) role
  let proseTarget (node : String) (role : Name := `statement) : Informal.Realizations.RealizationKey :=
    ⟨label node, `P, `lean, role⟩
  let frontier := fixtureSnapshot {
    requirements := #[
      { key := nativeReq "n_native" `proof, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true },
      { key := nativeReq "n_refuted" `proof, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true },
      { key := nativeReq "n_both" `statement, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true }
    ]
    actions := #[
      { action := .finishNative (nativeReq "n_native" `proof),
        anchors := #[⟨label "n_native", `P, `lean, `proof⟩] },
      { action := .finishNative (nativeReq "n_refuted" `proof),
        anchors := #[⟨label "n_refuted", `P, `lean, `proof⟩] },
      { action := .finishNative (nativeReq "n_both" `statement),
        anchors := #[⟨label "n_both", `P, `lean, `statement⟩] },
      { action := .createTarget (proseTarget "n_prose_ready" `statement),
        anchors := #[⟨label "n_prose_ready", `P, `verso, `statement⟩] },
      { action := .createTarget (proseTarget "n_both" `proof),
        anchors := #[⟨label "n_both", `P, `verso, `proof⟩] }
    ]
  }
  let manifest : ManifestFile := {
    frontier
    tags := #[
      { id := "count-both" },
      { id := "count-passes" },
      { id := "count-steps" },
      { id := "count-uncaptured" },
      { id := "deferred", description := some "Declared tag with zero nodes." },
      { id := "refuted" },
      { id := "shared" }
    ]
    groups := #[{ label := `grp_core, title := "Core Group", declared := true }]
    previews := #[
      mkTrackedEntry "n_complete" .theorem #["count-steps", "shared"] (some (`alice, "Alice")) (some `grp_core),
      mkTrackedEntry "n_native" .theorem #["count-steps", "shared"] (some (`alice, "Alice")) (some `grp_core),
      mkTrackedEntry "n_refuted" .theorem #["count-steps", "refuted"] (some (`bob, "Bob")),
      mkTrackedEntry "n_prose_ready" .lemma #["count-steps", "count-passes"] (some (`bob, "Bob")) (some `grp_core),
      mkTrackedEntry "n_prose_blocked" .lemma #["count-passes"],
      mkTrackedEntry "n_both" .theorem #["count-both"],
      mkTrackedEntry "n_unassessed" .definition #["count-steps"],
      mkTrackedEntry "n_uncaptured" .definition #["count-uncaptured"]
    ]
    nodes := #[
      mkTrackedRow "n_complete" (some completeAssessment) (some { satisfied := 1, total := 1 }),
      mkTrackedRow "n_native" (some unfinishedProofAssessment) (some { satisfied := 0, total := 1 }),
      mkTrackedRow "n_refuted" (some unfinishedProofAssessment) (some { satisfied := 0, total := 1 }),
      mkTrackedRow "n_prose_ready" (some proseOnlyAssessment) (some { satisfied := 0, total := 1 }),
      mkTrackedRow "n_prose_blocked" (some proseOnlyAssessment) (some { satisfied := 0, total := 1 }),
      mkTrackedRow "n_both" (some { statement := some .unfinished }) (some { satisfied := 0, total := 2 }),
      mkTrackedRow "n_unassessed" (some proseOnlyAssessment) (some { satisfied := 0, total := 0 }),
      mkTrackedRow "n_uncaptured" none none
    ]
  }
  let query (args : List String) : IO Json :=
    match executeQuery manifest args with
    | .ok json => pure json
    | .error err => throw <| IO.userError s!"Query {args} failed: {err}"
  let entryLabels (rows : Array Json) := rows.filterMap (jsonStringField? · "label")
  let checkCounts (obj : Json) (key : String) (expected : Informal.Progress.ProgressCounts) : IO Unit := do
    let some bucket := jsonField? obj key
      | throw <| IO.userError s!"Missing bucket '{key}' in {obj.compress}"
    match fromJson? (α := Informal.Progress.ProgressCounts) bucket with
    | .ok actual =>
      unless actual == expected do
        throw <| IO.userError s!"Bucket '{key}' mismatch: expected {repr expected}, got {repr actual}"
    | .error err =>
      throw <| IO.userError s!"Malformed ProgressCounts for '{key}': {err}"
  -- 1. `stats.ready` matches unified `work-queue` and `prose-backlog` without overlap bugs.
  let stats ← query ["stats"]
  let some readyJson := jsonField? stats "ready"
    | throw <| IO.userError "stats missing ready"
  unless (jsonField? stats "actionableCount").isNone &&
      (jsonField? stats "readyProseCount").isNone &&
      (jsonField? stats "incompleteByTag").isNone &&
      jsonNatField? readyJson "nodes" == some 4 &&
      jsonNatField? readyJson "finishNative" == some 3 &&
      jsonNatField? readyJson "createTarget" == some 2 do
    throw <| IO.userError s!"Unexpected stats.ready: {stats.compress}"
  -- 2. `stats.byTag`, `stats.byOwner`, `stats.byKind` share uniform ProgressCounts and agree with `labels` & `work-queue`.
  let some byTag := jsonField? stats "byTag" | throw <| IO.userError "stats missing byTag"
  let some byOwner := jsonField? stats "byOwner" | throw <| IO.userError "stats missing byOwner"
  let some byKind := jsonField? stats "byKind" | throw <| IO.userError "stats missing byKind"
  checkCounts byTag "count-steps" { total := 5, complete := 1, incomplete := 3, unassessed := 1, uncaptured := 0, ready := 3 }
  checkCounts byTag "shared" { total := 2, complete := 1, incomplete := 1, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts byTag "refuted" { total := 1, complete := 0, incomplete := 1, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts byTag "count-passes" { total := 2, complete := 0, incomplete := 2, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts byTag "count-both" { total := 1, complete := 0, incomplete := 1, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts byTag "count-uncaptured" { total := 1, complete := 0, incomplete := 0, unassessed := 0, uncaptured := 1, ready := 0 }
  checkCounts byOwner "alice" { total := 2, complete := 1, incomplete := 1, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts byOwner "bob" { total := 2, complete := 0, incomplete := 2, unassessed := 0, uncaptured := 0, ready := 2 }
  checkCounts byKind "theorem" { total := 4, complete := 1, incomplete := 3, unassessed := 0, uncaptured := 0, ready := 3 }
  checkCounts byKind "lemma" { total := 2, complete := 0, incomplete := 2, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts byKind "definition" { total := 2, complete := 0, incomplete := 0, unassessed := 1, uncaptured := 1, ready := 0 }
  for tag in #["count-steps", "shared", "refuted", "count-passes", "count-both", "count-uncaptured"] do
    let some bucketJson := jsonField? byTag tag | throw <| IO.userError s!"Missing byTag[{tag}]"
    let bucket ← IO.ofExcept (fromJson? (α := Informal.Progress.ProgressCounts) bucketJson)
    let allTagRows := (jsonArrayField? (← query ["labels", "--tag", tag]) "labels").getD #[]
    let openTagRows := (jsonArrayField? (← query ["labels", "--completion", "incomplete", "--tag", tag]) "labels").getD #[]
    let readyTagRows := (jsonArrayField? (← query ["work-queue", "--tag", tag]) "entries").getD #[]
    unless allTagRows.size == bucket.total && openTagRows.size == bucket.incomplete && readyTagRows.size == bucket.ready do
      throw <| IO.userError s!"stats.byTag[{tag}] disagreed with labels/work-queue"
  -- 3. Unified `work-queue` includes all ready native + prose work by default with an `actions` array.
  let defaultQueue ← query ["work-queue"]
  let defaultEntries := (jsonArrayField? defaultQueue "entries").getD #[]
  unless entryLabels defaultEntries == #["n_native", "n_refuted", "n_prose_ready", "n_both"] &&
      defaultEntries.size == 4 do
    throw <| IO.userError s!"Unexpected unified work-queue: {defaultQueue.compress}"
  let some proseEntry := defaultEntries.find? (fun row => jsonStringField? row "label" == some "n_prose_ready")
    | throw <| IO.userError "Missing n_prose_ready in unified work-queue"
  unless (jsonArrayField? proseEntry "actions").any (fun acts =>
      acts.size == 1 && acts.all (fun a => jsonStringField? a "kind" == some "create-target")) do
    throw <| IO.userError s!"Unexpected prose work-queue entry: {proseEntry.compress}"
  -- Dual-action node appears once with BOTH actions in `actions`, carrying exact requirement keys.
  let some bothEntry := defaultEntries.find? (fun row => jsonStringField? row "label" == some "n_both")
    | throw <| IO.userError "Missing n_both in unified work-queue"
  unless (jsonArrayField? bothEntry "actions").any (fun acts =>
      acts.size == 2 &&
      acts.any (fun a =>
        jsonStringField? a "kind" == some "finish-native" &&
        jsonStringField? a "stage" == some "statement" &&
        jsonField? a "requirement" == some (toJson (nativeReq "n_both" `statement))) &&
      acts.any (fun a => jsonStringField? a "kind" == some "create-target")) do
    throw <| IO.userError s!"Unexpected dual-action work-queue entry: {bothEntry.compress}"
  -- 4. `--action` filters both entries and their emitted `actions` array.
  let nativeOnly := (jsonArrayField? (← query ["work-queue", "--action", "finish-native"]) "entries").getD #[]
  let proseOnly := (jsonArrayField? (← query ["work-queue", "--action", "create-target"]) "entries").getD #[]
  let readyBacklog := (jsonArrayField? (← query ["prose-backlog", "--ready-only"]) "entries").getD #[]
  unless entryLabels nativeOnly == #["n_native", "n_refuted", "n_both"] &&
      nativeOnly.all (fun row => (jsonArrayField? row "actions").any (fun acts => acts.all (jsonStringField? · "kind" == some "finish-native"))) &&
      entryLabels proseOnly == #["n_prose_ready", "n_both"] &&
      proseOnly.all (fun row => (jsonArrayField? row "actions").any (fun acts => acts.all (jsonStringField? · "kind" == some "create-target"))) &&
      entryLabels proseOnly == entryLabels readyBacklog do
    throw <| IO.userError s!"--action filtering disagreed with expected queue / prose-backlog"
  -- 5. Shared filter across `labels` and `work-queue`: case-normalized tags, `--exclude-tag`, `--group`, `--owner`, `--kind`, repeated flags.
  let filtered ← query ["work-queue", "--tag", "Count-Steps", "--exclude-tag", "REFUTED"]
  unless entryLabels ((jsonArrayField? filtered "entries").getD #[]) == #["n_native", "n_prose_ready"] do
    throw <| IO.userError s!"Case-normalized work-queue filter failed: {filtered.compress}"
  let groupFiltered ← query ["work-queue", "--group", "Core Group", "--exclude-tag", "refuted"]
  unless entryLabels ((jsonArrayField? groupFiltered "entries").getD #[]) == #["n_native", "n_prose_ready"] do
    throw <| IO.userError s!"Group-filtered work-queue failed: {groupFiltered.compress}"
  let labelsGroupExclude ← query ["labels", "--group", "grp_core", "--exclude-tag", "SHARED"]
  unless entryLabels ((jsonArrayField? labelsGroupExclude "labels").getD #[]) == #["n_prose_ready"] do
    throw <| IO.userError s!"Shared labels --group/--exclude-tag filter failed: {labelsGroupExclude.compress}"
  let repeatedTag ← query ["work-queue", "--tag", "count-steps", "--tag", "shared"]
  unless entryLabels ((jsonArrayField? repeatedTag "entries").getD #[]) == #["n_native"] do
    throw <| IO.userError s!"Unexpected repeated --tag work-queue: {repeatedTag.compress}"
  let repeatedExclude ← query ["work-queue", "--exclude-tag", "refuted", "--exclude-tag", "count-both"]
  unless entryLabels ((jsonArrayField? repeatedExclude "entries").getD #[]) == #["n_native", "n_prose_ready"] do
    throw <| IO.userError s!"Unexpected repeated --exclude-tag work-queue: {repeatedExclude.compress}"
  -- Declared tag with zero nodes: listed in `vbp query tags`, yields 0 matches, and excludes nothing;
  -- unknown tags fail in both `--tag` and `--exclude-tag` across `labels` and `work-queue`.
  let declaredTagsJson ← query ["tags"]
  let declaredTagNames := ((jsonArrayField? declaredTagsJson "tags").getD #[]).filterMap (·.getStr?.toOption)
  unless declaredTagNames.contains "deferred" do
    throw <| IO.userError s!"vbp query tags omitted 0-node declared tag 'deferred': {declaredTagsJson.compress}"
  unless ((jsonArrayField? (← query ["labels", "--tag", "deferred"]) "labels").getD #[]).isEmpty &&
      ((jsonArrayField? (← query ["work-queue", "--tag", "DEFERRED"]) "entries").getD #[]).isEmpty &&
      entryLabels ((jsonArrayField? (← query ["work-queue", "--exclude-tag", "deferred"]) "entries").getD #[]) ==
        entryLabels defaultEntries do
    throw <| IO.userError "Declared 0-node tag 'deferred' did not return 0 / exclude nothing"
  for unknownTagQuery in [
    ["labels", "--tag", "no-such-tag"],
    ["labels", "--exclude-tag", "no-such-tag"],
    ["work-queue", "--tag", "no-such-tag"],
    ["work-queue", "--exclude-tag", "no-such-tag"]
  ] do
    match executeQuery manifest unknownTagQuery with
    | .ok json =>
      throw <| IO.userError s!"Expected unknown tag error for {unknownTagQuery}, got {json.compress}"
    | .error err =>
      unless err.contains "Unknown Blueprint tag 'no-such-tag'" do
        throw <| IO.userError s!"Unexpected unknown tag error for {unknownTagQuery}: {err}"
  -- 6. CLI option validation and `--site` interop for shared filter + `--action`.
  for badQuery in [
    ["work-queue", "--include-prose"],
    ["work-queue", "--action"],
    ["work-queue", "--action", "bogus"],
    ["work-queue", "--action", "finish-native", "--action", "create-target"],
    ["labels", "--action", "finish-native"],
    ["work-queue", "--tag"],
    ["work-queue", "--tag", ""],
    ["work-queue", "--tag", "--exclude-tag"],
    ["work-queue", "--exclude-tag"],
    ["work-queue", "--group"],
    ["work-queue", "--group", "a", "--group", "b"],
    ["work-queue", "--bogus"],
    ["work-queue", "extra"]
  ] do
    if (VersoBlueprint.Vbp.parseQueryPlan badQuery).isOk then
      throw <| IO.userError s!"Expected parseQueryPlan to reject {badQuery}"
  for validSiteOrder in [
    ["--site", "_out/custom", "work-queue", "--action", "create-target", "--exclude-tag", "refuted"],
    ["work-queue", "--site", "_out/custom", "--action", "create-target", "--exclude-tag", "refuted"],
    ["work-queue", "--action", "create-target", "--exclude-tag", "refuted", "--site", "_out/custom"]
  ] do
    match VersoBlueprint.Vbp.Main.parseQuerySiteOptions validSiteOrder {} with
    | .ok opts =>
        unless opts.site.toString == "_out/custom" &&
            opts.rest == ["work-queue", "--action", "create-target", "--exclude-tag", "refuted"] do
          throw <| IO.userError s!"Unexpected parseQuerySiteOptions for {validSiteOrder}"
    | .error err =>
        throw <| IO.userError s!"parseQuerySiteOptions failed for {validSiteOrder}: {err}"
  for badWithSite in [
    ["query", "work-queue", "--action", "--site", "_out/does-not-exist", "finish-native"],
    ["query", "work-queue", "--tag", "--site", "_out/does-not-exist", "foo"],
    ["query", "work-queue", "--exclude-tag", "--site", "_out/does-not-exist", "refuted"],
    ["query", "labels", "--group", "--site", "_out/does-not-exist", "grp_core"]
  ] do
    let (out, code) ← IO.FS.withIsolatedStreams (VersoBlueprint.Vbp.Main.main badWithSite)
    unless code == 2 && out.contains "got option '--site'" do
      throw <| IO.userError s!"Expected exit 2 rejecting --site as filter value for {badWithSite}, got code={code}, out={out}"
  -- 7. Canonical owner/group ID resolution (collisions & ambiguities) and multi-requirement native actions.
  let declReq (node : String) (declName : String) (role : Name) : Informal.Realizations.RequirementKey :=
    let rk : Informal.Realizations.RealizationKey := ⟨label node, `P, `lean, role⟩
    .named (.declaration rk ⟨.forSystem `lean `P, declName⟩) role
  let reqTwoProofA := declReq "n_two_proofs" "P.proofA" `proof
  let reqTwoProofB := declReq "n_two_proofs" "P.proofB" `proof
  let reqMixedImpl := declReq "n_def_and_thm" "P.defStub" `implementation
  let reqMixedProof := declReq "n_def_and_thm" "P.thmStub" `proof
  let collisionFrontier := fixtureSnapshot {
    requirements := #[
      { key := reqTwoProofA, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true },
      { key := reqTwoProofB, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true },
      { key := reqMixedImpl, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true },
      { key := reqMixedProof, prerequisites := #[], status := .pending, localStatus := .pending,
        contract := .check "lean", ordinaryNative := true }
    ]
    actions := #[
      { action := .finishNative reqTwoProofA, anchors := #[⟨label "n_two_proofs", `P, `lean, `proof⟩] },
      { action := .finishNative reqTwoProofB, anchors := #[⟨label "n_two_proofs", `P, `lean, `proof⟩] },
      { action := .finishNative reqMixedImpl, anchors := #[⟨label "n_def_and_thm", `P, `lean, `implementation⟩] },
      { action := .finishNative reqMixedProof, anchors := #[⟨label "n_def_and_thm", `P, `lean, `proof⟩] }
    ]
  }
  let collisionManifest : ManifestFile := {
    frontier := collisionFrontier
    tags := #[{ id := "t" }]
    groups := #[
      { label := `grp_a, title := "Shared Title", declared := true },
      { label := `grp_b, title := "Shared Title", declared := true }
    ]
    previews := #[
      mkTrackedEntry "n_alice" .theorem #["t"] (some (`alice, "Team")) (some `grp_a),
      mkTrackedEntry "n_bob" .theorem #["t"] (some (`bob, "Team")) (some `grp_b),
      mkTrackedEntry "n_guest_1" .theorem #["t"] (some (`guest, "alice")),
      mkTrackedEntry "n_guest_2" .theorem #["t"] (some (`guest, "alice")),
      mkTrackedEntry "n_two_proofs" .theorem #["t"] (some (`alice, "Team")),
      mkTrackedEntry "n_def_and_thm" .theorem #["t"] (some (`bob, "Team"))
    ]
    nodes := #[
      mkTrackedRow "n_alice" (some completeAssessment) (some { satisfied := 1, total := 1 }),
      mkTrackedRow "n_bob" (some completeAssessment) (some { satisfied := 1, total := 1 }),
      mkTrackedRow "n_guest_1" (some completeAssessment) (some { satisfied := 1, total := 1 }),
      mkTrackedRow "n_guest_2" (some completeAssessment) (some { satisfied := 1, total := 1 }),
      mkTrackedRow "n_two_proofs" (some unfinishedProofAssessment) (some { satisfied := 0, total := 2 }),
      mkTrackedRow "n_def_and_thm" (some { implementation := some .unfinished, proof := some .unfinished })
        (some { satisfied := 0, total := 2 })
    ]
  }
  let queryCollision (args : List String) : IO Json :=
    match executeQuery collisionManifest args with
    | .ok json => pure json
    | .error err => throw <| IO.userError s!"Collision query {args} failed: {err}"
  let expectCollisionErr (args : List String) (expected : String) : IO Unit := do
    match executeQuery collisionManifest args with
    | .ok json => throw <| IO.userError s!"Expected {args} to fail with '{expected}', got {json.compress}"
    | .error err =>
      unless err.contains expected do
        throw <| IO.userError s!"Expected '{expected}' for {args}, got '{err}'"
  -- `stats.byOwner` keys by canonical owner ID (3 owners, not collapsed to 2 display names).
  let cStats ← queryCollision ["stats"]
  let some cByOwner := jsonField? cStats "byOwner" | throw <| IO.userError "collision stats missing byOwner"
  checkCounts cByOwner "alice" { total := 2, complete := 1, incomplete := 1, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts cByOwner "bob" { total := 2, complete := 1, incomplete := 1, unassessed := 0, uncaptured := 0, ready := 1 }
  checkCounts cByOwner "guest" { total := 2, complete := 2, incomplete := 0, unassessed := 0, uncaptured := 0, ready := 0 }
  unless (jsonField? cByOwner "Team").isNone do
    throw <| IO.userError s!"byOwner must be keyed by canonical ID, not display name: {cByOwner.compress}"
  -- Exact ID `alice` matches ONLY `alice`, never `guest` whose display name is `alice`.
  let aliceLabels := entryLabels ((jsonArrayField? (← queryCollision ["labels", "--owner", "alice"]) "labels").getD #[])
  let guestLabels := entryLabels ((jsonArrayField? (← queryCollision ["labels", "--owner", "guest"]) "labels").getD #[])
  let grpALabels := entryLabels ((jsonArrayField? (← queryCollision ["labels", "--group", "grp_a"]) "labels").getD #[])
  unless aliceLabels == #["n_alice", "n_two_proofs"] &&
      guestLabels == #["n_guest_1", "n_guest_2"] &&
      grpALabels == #["n_alice"] do
    throw <| IO.userError s!"Canonical ID selection failed: alice={aliceLabels}, guest={guestLabels}, grp_a={grpALabels}"
  expectCollisionErr ["labels", "--owner", "Team"] "Ambiguous Blueprint owner 'Team'"
  expectCollisionErr ["work-queue", "--owner", "Team"] "Ambiguous Blueprint owner 'Team'"
  expectCollisionErr ["labels", "--owner", "nobody"] "No entry in this site has Blueprint owner 'nobody'"
  expectCollisionErr ["labels", "--group", "Shared Title"] "Ambiguous Blueprint group 'Shared Title'"
  expectCollisionErr ["labels", "--group", "no_such_group"] "Unknown Blueprint group 'no_such_group'"
  -- Multi-requirement native actions: neither distinct proof requirements nor implementation+proof collapse.
  let cQueue := (jsonArrayField? (← queryCollision ["work-queue"]) "entries").getD #[]
  let some twoProofsRow := cQueue.find? (fun r => jsonStringField? r "label" == some "n_two_proofs")
    | throw <| IO.userError s!"Missing n_two_proofs in work-queue: {cQueue}"
  let some defThmRow := cQueue.find? (fun r => jsonStringField? r "label" == some "n_def_and_thm")
    | throw <| IO.userError s!"Missing n_def_and_thm in work-queue: {cQueue}"
  unless (jsonArrayField? twoProofsRow "actions").any (fun acts =>
      acts.size == 2 &&
      acts.any (fun a => jsonField? a "requirement" == some (toJson reqTwoProofA) && jsonStringField? a "stage" == some "proof") &&
      acts.any (fun a => jsonField? a "requirement" == some (toJson reqTwoProofB) && jsonStringField? a "stage" == some "proof")) do
    throw <| IO.userError s!"Expected both proof requirements in work-queue: {twoProofsRow.compress}"
  unless (jsonArrayField? defThmRow "actions").any (fun acts =>
      acts.size == 2 &&
      acts.any (fun a => jsonField? a "requirement" == some (toJson reqMixedImpl) && jsonStringField? a "stage" == some "implementation") &&
      acts.any (fun a => jsonField? a "requirement" == some (toJson reqMixedProof) && jsonStringField? a "stage" == some "proof")) do
    throw <| IO.userError s!"Expected both implementation and proof actions in work-queue: {defThmRow.compress}"

end StatsAndWorkQueueFilters

end Verso.VersoBlueprintTests.Vbp
