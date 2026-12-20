/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprint.Vbp

namespace Verso.VersoBlueprintTests.BlueprintPreviewResources

open Lean Verso Genre Manual Informal
open Verso.VersoBlueprintTests.Blueprint.Support

-- Choices carry their own branches: fragments from independent producers can
-- be composed, copied, and resolved repeatedly without a shared mutable session.
#eval show IO Unit from do
  let some keyA := PreviewKey.ofString? (PreviewCache.statementKey `choice_a)
    | throw <| IO.userError "Invalid choice A key"
  let some keyB := PreviewKey.ofString? (PreviewCache.statementKey `choice_b)
    | throw <| IO.userError "Invalid choice B key"
  let exact key present absent := PreviewResources.deferred key present absent false
  let a := exact keyA (fun _ => .text "A+") (fun _ => .text "A-")
  let b := exact keyB (fun _ => .text "B+") (fun _ => .text "B-")
  let nested := exact keyA (fun _ => .seq #[a, b]) (fun _ => b)
  let combined : Output.Html := .seq #[a, b, nested, a]
  let .ok resolved := PreviewResources.finish (· == keyA) combined
    | throw <| IO.userError "Independent choices failed to compose"
  unless resolved.render == "A+B-A+B-A+" do
    throw <| IO.userError s!"Choice resolved another producer's content: {resolved.render}"
  let .ok repeated := PreviewResources.finish (fun _ => false) resolved
    | throw <| IO.userError "Resolved HTML could not be finalized again"
  unless repeated.render == resolved.render do
    throw <| IO.userError "Finalization changed already resolved HTML"
  let raw := "<verso-blueprint-preview-choice key=\"opaque\">external HTML</verso-blueprint-preview-choice>"
  let .ok rawResult := PreviewResources.finish (fun _ => false) (.raw raw)
    | throw <| IO.userError "Opaque HTML was interpreted as a choice"
  unless rawResult.render == raw do
    throw <| IO.userError "Finalization rewrote opaque HTML"
  let malformed : Output.Html := .element "verso-blueprint-preview-choice" #[] .empty
  let emptyKey : Output.Html := .element "verso-blueprint-preview-choice" #[("key", "")]
    (.seq #[.text "present", .text "absent"])
  let presence := exact keyA (fun _ => .text "body") (fun _ => .empty)
  unless !PreviewResources.htmlIsBlank malformed && !PreviewResources.htmlIsBlank presence do
    throw <| IO.userError "Blank-body filtering concealed an invalid choice"
  let discarded := exact keyA (fun _ => .text "selected") (fun _ => malformed)
  let .ok selected := PreviewResources.finish (fun _ => true) discarded
    | throw <| IO.userError "Finalization inspected a discarded alternative"
  unless selected.render == "selected" &&
      !(PreviewResources.finish (fun _ => false) discarded).isOk do
    throw <| IO.userError "Finalization did not validate the selected alternative"
  for (fragment, diagnostic) in #[(malformed, "Malformed"), (emptyKey, "Empty"),
      (presence, "changes body presence")] do
    match PreviewResources.finish (fun _ => true) fragment with
    | .error message =>
      unless hasSubstr message diagnostic do
        throw <| IO.userError s!"Unexpected choice diagnostic: {message}"
    | .ok _ => throw <| IO.userError s!"Invalid choice accepted: {diagnostic}"

-- A local display label changes the title, never the identity used to join blocks.
#eval show IO Unit from do
  let entry : PreviewManifest.Entry := {
    label := `heading_target, key := "heading_target", targetKind := .block
    facet := .statement, kind := some .theorem, title := "Theorem 2"
    displayCaption := some "  Result  ", displayLabel := some "2" }
  let render := fun facet => PreviewManifest.BlockRender.renderWithRenderedContent {}
    { entry with facet } { body := .text "body" }
    (opts := { displayLabelOverride? := some " A " }) |>.render
  let statement := render .statement
  let proof := render .proof
  unless entry.heading.title == "Result 2" && (entry.heading (some "")).title == "Result" &&
      hasSubstr statement "data-bp-owner=\"heading_target\"" &&
      hasSubstr statement ">Result</span>" && hasSubstr statement ">A</span>" &&
      hasSubstr proof ">Proof<span class=\"bp_proof_of\"> of Result A</span>." do
    throw <| IO.userError "Statement and proof disagree on the overridden heading"

-- The style family is shared, but every statement retains its own selectors.
#eval show IO Unit from do
  for (kind, stem, family) in #[
      (Data.NodeKind.definition, "definition", "definition"),
      (.proposition, "proposition", "plain"), (.lemma, "lemma", "plain"),
      (.theorem, "theorem", "plain"), (.corollary, "corollary", "plain")] do
    let display : NodeDisplay := { label := `heading_target, kind }
    let numbered := { display with number? := some "4.2" }
    let html := (renderInformalBlockShell {
      style := .ofInProgressKind (.statement kind)
      labelText := display.label.toString
      heading := numbered.numberedHeading?.get!
    } .empty).render
    unless display.numberedHeading?.isNone && display.title == "heading_target" &&
        numbered.title == s!"{kind} 4.2" &&
        hasSubstr html s!"{stem}_thmwrapper theorem-style-{family} bp_kind_{stem} bp_style_{family}" &&
        !(hasSubstr html s!"{stem}_thmwrapper {stem}_thmwrapper") &&
        hasSubstr html s!"{stem}_thmheading" && hasSubstr html s!"{stem}_thmcaption" &&
        hasSubstr html s!"{stem}_thmlabel" && hasSubstr html s!"{stem}_thmcontent" do
      throw <| IO.userError s!"Incorrect heading for {kind}"

-- Manifest-backed shells retain the same empty-status signals as live headers.
-- Proofs keep only their own relation controls.
#eval show IO Unit from do
  let statement : PreviewManifest.Entry := {
    label := `header_policy, key := "header_policy", targetKind := .block
    facet := .statement, kind := some .theorem, title := "Theorem 1" }
  let render := fun entry => PreviewManifest.BlockRender.renderWithRenderedContent {} entry
    { body := .text "body" } |>.render
  let statementHtml := render statement
  let proofConfig : PreviewManifest.BlockRender.RenderConfig := {
    relationPanels := { wrapClass := fun kind =>
      if kind == .uses then "proof-uses-only"
      else panic! "Proof rendering constructed a statement-only relation panel" }
  }
  let proofHtml := PreviewManifest.BlockRender.renderWithRenderedContent proofConfig
    { statement with facet := .proof } { body := .text "body" } |>.render
  unless hasSubstr statementHtml "No reverse dependencies" &&
      hasSubstr statementHtml "No associated Lean declarations" &&
      !(hasSubstr proofHtml "No reverse dependencies") &&
      !(hasSubstr proofHtml "No associated Lean declarations") do
    throw <| IO.userError "Manifest-backed header visibility differs from the shared facet policy"

theorem resourceWitness (n : Nat) : n + 0 = n := Nat.add_zero n

#docs (Manual) omittedDoc "Omitted resource" :=
:::::::
:::theorem "resource_omitted"
This known node is deliberately omitted from the selected document.
:::
:::::::

#docs (Manual) nestedDoc "Nested occurrence" :=
:::::::
:::lemma_ "resource_nested" (parent := "resource_group")
Nested relations use {uses "resource_missing" (origin := "automatic") (intent := "technical")}[],
{uses "resource_markup"}[], and {uses "resource_statement"}[].
A custom nested reference: {bpref "resource_missing"}[Nested unavailable target].
:::
:::::::

#docs (Manual) resourceDoc "Preview resources" :=
:::::::
:::group "resource_group"
Resource group
:::

:::theorem "resource_statement" (lean := "resourceWitness") (parent := "resource_group")
The rendered statement has one preview resource and uses {uses "resource_markup"}[]
and {uses "resource_missing" (intent := "technical")}[].
:::

:::proof "resource_statement"
The proof uses {uses "resource_missing"}[].
:::

:::theorem "resource_missing" (parent := "resource_group")
A synthetic renderer will omit this body. It uses {uses "resource_statement"}[].
:::

:::theorem "resource_single" (parent := "resource_group")
This node has one dependency: {uses "resource_missing"}[].
:::

References: {bpref "resource_statement"}[Available target],
{bpref "resource_missing"}[Unavailable target], {bpref "resource_missing"}[],
{bpref "resource_markup"}[Semantic-only target], and {bpref "resource_omitted"}[].

```md "resource_markup" (slot := statement)
This semantic-only node must remain in the graph without a preview link.
```

{blueprint_graph}
:::::::

private def model : RenderModel := blueprint_render_model%

-- The render model transports one accepted capture to every node occurrence.
#eval show IO Unit from do
  let some node := model.nodes.find? (·.label == `resource_statement)
    | throw <| IO.userError "Render model omitted the captured resource node"
  let some assessment := node.assessment
    | throw <| IO.userError "Render model omitted its realization assessment"
  unless assessment.hasNative || model.frontier.realizations.any (·.key.node == node.label) do
    throw <| IO.userError "Render model lost the node's captured realizations"

private def siteDirectory (config : Manual.Config) (mode : Mode) : System.FilePath :=
  config.destination / (match mode with | .single => "html-single" | .multi => "html-multi")

private def readGraphHtml (site : System.FilePath) (mode : Mode) : IO String :=
  IO.FS.readFile (site / (match mode with
    | .single => "index.html"
    | .multi => "Dependency-Graph/index.html"))

private structure EmittedFiles where
  manifest : PreviewManifest.File
  htmlCache : PreviewManifest.HtmlCache.File

private def readFiles (root : System.FilePath) : IO EmittedFiles := do
  pure {
    manifest := ← PreviewManifest.readFile (root / "-verso-data" / PreviewManifest.manifestFilename)
    htmlCache := ← PreviewManifest.HtmlCache.readFile (root / "-verso-data" / PreviewManifest.htmlCacheFilename)
  }

-- Exercise actual generation rather than just comparing finalization wrappers.
-- A probe inside the informal body renders once for its resource and once for its page.
-- Export and post-render callbacks must reuse the prepared resources.
#eval show IO Unit from do
  let suffix ← IO.rand 0 1000000000000
  let root := (← IO.currentDir) / ".lake/build/tmp/preview-resources" / toString suffix
  IO.FS.createDirAll root
  let renders ← IO.mkRef 0
  let impls : ExtensionImpls := extension_impls%
  let impls := impls.insertBlock `resourceProbe {
    traverse := fun _ _ _ => pure none
    toHtml := some fun _ _ _ _ _ => do
      renders.modify (· + 1)
      -- This extension owns a rendered fragment. Typed code panels no longer
      -- seed the fragment table as a side effect.
      let id ← modifyGet fun (st : Verso.Code.Hover.State Output.Html) =>
        let (id, dedup) := st.dedup.insert (.text "probe hover")
        (id, { st with dedup })
      pure (.element "span" #[("data-verso-hover", toString id)] (.text "resource-probe"))
    toTeX := none }
  let impls := impls.insertBlock `blankResource {
    traverse := fun _ _ _ => pure none
    toHtml := some fun _ _ _ _ _ => pure .empty
    toTeX := none }
  -- Compiled occurrences can be nested by document composition even though
  -- authored Blueprint directives prohibit nested registrations.
  let nested : Doc.Block Manual := .concat nestedDoc.toPart.content
  let text := { resourceDoc.toPart with
    content := resourceDoc.toPart.content.map fun block => block.rewriteOther
      (fun go container contents => .other container (contents.map go))
      (fun _ go container contents =>
        let contents := contents.map go
        if container.name == ``Informal.Block.informal then
          match fromJson? (α := BlockOccurrence) container.data with
          | .ok occurrence =>
            if occurrence.label == `resource_missing then
              .other container #[.other { name := `blankResource } #[]]
            else if occurrence.label == `resource_statement && !occurrence.isProof then
              .other container (contents.push nested |>.push (.other { name := `resourceProbe } #[]))
            else .other container contents
          | .error _ => .other container contents
        else .other container contents) }
  for mode in #[Mode.single, .multi] do
    let isSingle := match mode with | .single => true | .multi => false
    let modeName := match mode with | .single => "single" | .multi => "multi"
    let output := root / modeName
    let cfg : RenderConfig := {
      features := {}
      destination := output
      emitHtmlSingle := if isSingle then .immediately else .no
      emitHtmlMulti := if !isSingle then .immediately else .no }
    let seen ← IO.mkRef false
    let step : PreviewManifest.BlueprintExtraStep := fun prepared => do
      let some files := prepared.previewFiles?
        | throw <| IO.userError "Post-render step did not receive prepared resources"
      let path := siteDirectory prepared.config.toConfig prepared.mode
      let emitted ← readFiles path
      let some sourceNode := model.nodes.find? (·.label == `resource_statement)
        | throw <| IO.userError "Render model lost the resource node"
      let some sourceAssessment := sourceNode.assessment
        | throw <| IO.userError "Render model lost the realization assessment"
      let projected := (emitted.manifest.findNodeRow? "resource_statement").bind (·.assessment)
      unless projected == some sourceAssessment do
        throw <| IO.userError "Preview manifest did not preserve the captured node assessment"
      unless toJson files.manifest == toJson emitted.manifest &&
          toJson files.htmlCache == toJson emitted.htmlCache do
        throw <| IO.userError "Export rebuilt or changed the prepared resources"
      let page ← IO.FS.readFile (path / "index.html")
      let missingKey := PreviewCache.key `resource_missing .statement
      let markupKey := PreviewSource.externalMarkupKey `resource_markup
      let availableKey := PreviewCache.key `resource_statement .statement
      unless (emitted.manifest.findNodeRow? "resource_missing").any (fun row =>
          row.primaryKey.isNone && row.bodyless.any (·.label == `resource_missing)) &&
          (emitted.manifest.findPrimaryQueryableEntry? "resource_statement").any (·.key == availableKey) do
        throw <| IO.userError "Expected bodyless metadata and the statement's primary resource"
      unless !(hasSubstr page s!"data-bp-preview-key=\"{missingKey}\"") &&
          !(hasSubstr page s!"data-bp-preview-key=\"{markupKey}\"") &&
          hasSubstr page s!"data-bp-preview-key=\"{availableKey}\"" do
        throw <| IO.userError "Page inline references disagree with prepared availability"
      let .ok reference := RenderingResolution.reference prepared.state `resource_missing
        | throw <| IO.userError "Unavailable preview lost its semantic reference"
      let some href := reference.href | throw <| IO.userError "Unavailable preview lost its link"
      unless hasSubstr page s!"<a href=\"{href}\" title=\"resource_missing\">Unavailable target</a>" &&
          hasSubstr page s!"<a href=\"{href}\" title=\"resource_missing\">{reference.title}</a>" &&
          hasSubstr page "resource_omitted" do
        throw <| IO.userError "Unavailable previews changed link text, titles, or omitted-node fallback"
      let some cached := (← previewBodyHtml? files availableKey)
        | throw <| IO.userError "Missing statement resource"
      unless !(hasSubstr cached s!"data-bp-preview-key=\"{missingKey}\"") &&
          !(hasSubstr cached s!"data-bp-preview-key=\"{markupKey}\"") &&
          hasSubstr cached s!"data-bp-preview-key=\"{availableKey}\"" &&
          hasSubstr cached s!"<a href=\"{href}\" title=\"resource_missing\">Nested unavailable target</a>" do
        throw <| IO.userError "Cached references changed links or retained unavailable previews"
      for entry in files.htmlCache.entries do
        if hasSubstr entry.html "verso-blueprint-preview-choice" then
          throw <| IO.userError "Deferred render marker leaked into a serialized resource"
      for doc in files.htmlCache.hoverDocs do
        unless !(hasSubstr doc.html "verso-blueprint-preview-choice") do
          throw <| IO.userError "Deferred render marker leaked into a hover payload"
      let reader := files.manifest.index
      for (label, facet, expected) in #[
          (`resource_statement, PreviewCache.Facet.statement, #["s", "it"]),
          (`resource_statement, .proof, #["p"]),
          (`resource_nested, .statement, #["s", "oa", "it"])] do
        let some entry := reader.findEntry? (PreviewCache.key label facet)
          | throw <| IO.userError s!"Missing relation source: {label}/{repr facet}"
        let panels := reader.panels label
        let some relation := (panels.usesForFacet entry.facet).find? (·.label == `resource_missing)
          | throw <| IO.userError "Manifest lost the unavailable dependency"
        unless relation.badgeCodes == expected do
          throw <| IO.userError s!"Manifest facet badges changed: {relation.badgeCodes}, expected {expected}"
        let .ok data := RenderingResolution.canonical prepared.state label
          | throw <| IO.userError "Missing live relation source"
        let some live := (RelatedPanel.usesEntries prepared.state data (some facet)).find?
            (·.label == `resource_missing)
          | throw <| IO.userError "Live view lost the unavailable dependency"
        unless live.dependencies == relation.dependencies && live.badgeCodes == expected do
          throw <| IO.userError "Live and manifest relation facts disagree"
        let shell := PreviewManifest.BlockRender.renderWithRenderedContent {} entry
          { body := .text "body" } { uses := panels.uses } |>.render
        let mut found := false
        for part in (shell.splitOn "class=\"bp-relation-entries\">").drop 1 do
          let .ok rows := Json.parse (part.splitOn "</script>").head! >>=
              fromJson? (α := Array (Array Json))
            | throw <| IO.userError "Malformed manifest shell relation rows"
          for row in rows do
            if row[2]? == some (.str "resource_missing") then
              found := true
              -- A uses panel covers one facet, so its rows drop the statement/proof badge.
              let shown := expected.filter fun code => code != "s" && code != "p"
              unless row[4]? == some (toJson shown) do
                throw <| IO.userError "Manifest shell lost badges or mixed statement/proof metadata"
        unless found do
          throw <| IO.userError "Manifest shell omitted the dependency row"
      let mut nestedMissingRows := 0
      let mut nestedBadgeRows := 0
      for part in (cached.splitOn "class=\"bp-relation-entries\">").drop 1 do
        let .ok rows := Json.parse (part.splitOn "</script>").head! >>=
            fromJson? (α := Array (Array Json))
          | throw <| IO.userError "Malformed cached relation panel rows"
        for row in rows do
          if row[2]? == some (.str "resource_missing") then
            nestedMissingRows := nestedMissingRows + 1
            unless row[1]? == some Json.null && row[0]? == some (.str reference.title) &&
                row[3]? == some (.str href) do
              throw <| IO.userError "Cached relation lost metadata or retained an unavailable key"
            -- Uses panels cover one facet, so rows drop the statement badge.
            if row[4]? == some (toJson #["oa", "it"]) then
              nestedBadgeRows := nestedBadgeRows + 1
      unless nestedMissingRows > 0 && nestedBadgeRows == 1 do
        throw <| IO.userError "Cached nested block did not retain its relation panel"
      let mut missingRows := 0
      let mut missingBadges := 0
      for part in (page.splitOn "class=\"bp-relation-entries\">").drop 1 do
        let .ok rows := Json.parse (part.splitOn "</script>").head! >>=
            fromJson? (α := Array (Array Json))
          | throw <| IO.userError "Malformed relation panel rows"
        for row in rows do
          if row[2]? == some (.str "resource_missing") then
            missingRows := missingRows + 1
            unless row[1]? == some Json.null && row[0]? == some (.str reference.title) &&
                row[3]? == some (.str href) do
              throw <| IO.userError "Unavailable preview dropped relation metadata or retained a key"
            if row[4]? != some (toJson (#[] : Array String)) then
              missingBadges := missingBadges + 1
      unless missingRows >= 4 && missingBadges >= 3 do
        throw <| IO.userError s!"Missing uses/used-by/group rows or badges: {missingRows}/{missingBadges}"
      unless (files.manifest.findEntry? missingKey).isNone &&
          (← previewBodyHtml? files missingKey).isNone do
        throw <| IO.userError "Blank resource unexpectedly acquired a manifest or cache body"
      seen.set true
    let generate := fun config => IO.FS.withIsolatedStreams <|
      PreviewManifest.blueprintMainWithPreviewData text
        ["--external-markup-render", "none"] impls (config := config)
        (extraSteps := [step]) (model := model)
    renders.set 0
    let (_, code) ← generate cfg
    unless code == 0 && (← renders.get) == 2 && (← seen.get) do
      throw <| IO.userError s!"Immediate {modeName}: code={code}, renders={← renders.get}"
    let site := siteDirectory cfg.toConfig mode
    let files ← readFiles site
    let html ← readGraphHtml site mode
    let some afterTag := (html.splitOn "class=\"bp-graph-data\">")[1]?
      | throw <| IO.userError "Missing embedded graph"
    let graph : Informal.Graph.GraphData ← IO.ofExcept (Json.parse (afterTag.splitOn "</script>").head! >>= fromJson?)
    let some markup := graph.nodes.find? (·.label == `resource_markup)
      | throw <| IO.userError "Finalization removed a semantic-only graph node"
    let some statement := graph.nodes.find? (·.label == `resource_statement)
      | throw <| IO.userError "Finalization removed the statement node"
    unless markup.previewKey.isNone && statement.previewKey.isSome do
      throw <| IO.userError "Graph preview availability disagrees with rendered resources"
    let markupKey := PreviewSource.externalMarkupKey `resource_markup
    unless (files.manifest.findEntry? markupKey).isSome &&
        (files.htmlCache.findHtml? markupKey).isNone do
      throw <| IO.userError "Semantic-only markup did not retain its manifest-only entry"
    -- Hover data must be merged after page emission, including the cache side table.
    let docs ← IO.FS.readFile (site / "-verso-docs.json")
    let .ok docs := Json.parse docs | throw <| IO.userError "Malformed merged hover docs"
    unless !files.htmlCache.hoverDocs.isEmpty do
      throw <| IO.userError "Hover-transfer regression has no resource hover payloads"
    for hover in files.htmlCache.hoverDocs do
      unless (docs.getObjVal? (toString hover.id)).isOk do
        throw <| IO.userError "Page emission overwrote a resource hover entry"
    let checkpoint := root / s!"{modeName}.json"
    let delayed := { cfg with
      destination := root / s!"{modeName}-delayed"
      emitHtmlSingle := if isSingle then .delay checkpoint else .no
      emitHtmlMulti := if !isSingle then .delay checkpoint else .no }
    renders.set 0
    seen.set false
    let (_, code) ← generate delayed
    unless code == 0 && (← renders.get) == 0 && !(← seen.get) &&
        !(← delayed.destination.pathExists) do
      throw <| IO.userError "Delayed generation prepared or emitted preview resources"
    let resumed := { cfg with
      verbose := true
      destination := root / s!"{modeName}-resumed"
      emitHtmlSingle := if isSingle then .resumeFrom checkpoint else .no
      emitHtmlMulti := if !isSingle then .resumeFrom checkpoint else .no }
    let (messages, code) ← generate resumed
    unless code == 0 && (← renders.get) == 2 && (← seen.get) do
      throw <| IO.userError s!"Resume: code={code}, renders={← renders.get}, seen={← seen.get}: {messages}"
    unless hasSubstr messages "Finalized and serialized" &&
        !(hasSubstr messages "stringify") do
      throw <| IO.userError "Verbose rendering did not report final serialization"
    let restored ← readFiles (siteDirectory resumed.toConfig mode)
    let restoredHtml ← readGraphHtml (siteDirectory resumed.toConfig mode) mode
    unless hasSubstr restoredHtml (toJson graph).compress &&
        toJson files.manifest == toJson restored.manifest &&
        toJson files.htmlCache == toJson restored.htmlCache do
      throw <| IO.userError "Immediate and resumed preview resources differ"
    -- Plain generation keeps traversal candidates and does no resource rendering.
    renders.set 0
    let plain := { cfg with destination := root / s!"{modeName}-plain" }
    let (_, code) ← IO.FS.withIsolatedStreams <|
      PreviewManifest.blueprintMain text (extensionImpls := impls)
        (options := []) (config := plain) (model := model)
    unless code == 0 && (← renders.get) == 1 do
      throw <| IO.userError "Plain generation unexpectedly prepared preview resources"
    let plainSite := siteDirectory plain.toConfig mode
    unless !(← (plainSite / "-verso-data" / PreviewManifest.manifestFilename).pathExists) do
      throw <| IO.userError "Plain generation emitted preview data"
    let plainHtml ← readGraphHtml plainSite mode
    unless hasSubstr plainHtml markupKey do
      throw <| IO.userError "Plain generation lost its traversal preview candidate"
    let some afterTag := (plainHtml.splitOn "class=\"bp-graph-data\">")[1]?
      | throw <| IO.userError "Plain generation emitted no graph JSON"
    let rawGraph := (afterTag.splitOn "</script>").head!
    let .ok candidate := Json.parse rawGraph >>= fromJson? (α := Graph.GraphData)
      | throw <| IO.userError "Could not decode the plain generator's graph"
    let index := PreviewManifest.PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache
    -- Resource selection only assigns each node its resolved default preview: rebuilding
    -- the plain graph with those keys must give the prepared graph exactly.
    let some variant := candidate.variants[0]?
      | throw <| IO.userError "Plain generation emitted a graph without variants"
    let expected := ({ candidate.toModel with
      nodes := candidate.nodes.map fun node => { node with previewKey := index.defaultKey? node.label } }
      : Graph.GraphModel).finish candidate.key variant.options
    unless !candidate.edges.isEmpty && toJson expected == toJson graph &&
        graph.nodes.all (·.previewKey.all (index.resolves ·.value)) do
      throw <| IO.userError "Resource selection changed graph facts, links, or topology, or kept an unresolved key"

#docs (Manual) proofFallbackDoc "Prepared proof fallback" :=
:::::::
:::theorem "blank_statement_with_proof" (lean := "resourceWitness")
The statement body will render blank.
:::

:::proof "blank_statement_with_proof"
The proof's prepared marker.
:::

:::theorem "blank_statement_with_code" (lean := "resourceWitness")
This statement body will also render blank.
:::

:::theorem "blank_statement_only_proof"
This statement has no Lean code to display.
:::

:::proof "blank_statement_only_proof"
Only this proof will have a body.
:::

:::theorem "references_blank_statement_with_proof"
This node uses {uses "blank_statement_with_proof"}[] and {uses "blank_statement_with_code"}[].
:::

{bpref "blank_statement_with_proof"}[Preferred available preview]
and {bpref "blank_statement_with_code"}[Available Lean preview]

:::theorem "embedded_graph_body"
{blueprint_graph (direction := LR) (preview := hover) (previewPlacement := anchored)}
:::

{blueprint_summary}
:::::::

#eval show IO Unit from do
  let label := `blank_statement_with_proof
  let codeLabel := `blank_statement_with_code
  let statementKey := PreviewCache.statementKey label
  let proofKey := PreviewCache.proofKey label
  let codeKey := PreviewCache.statementKey codeLabel
  let impls : ExtensionImpls := extension_impls%
  let impls := impls.insertBlock `blankStatementBody {
    traverse := fun _ _ _ => pure none
    toHtml := some fun _ _ _ _ _ => pure .empty
    toTeX := none }
  let model : RenderModel := blueprint_render_model%
  let part := proofFallbackDoc.toPart
  let blocks := (part.content ++ part.subParts.flatMap (·.content)).map fun block => block.rewriteOther
    (fun go container contents => .other container (contents.map go))
    (fun _ go container contents =>
      if container.name == ``Informal.Block.informal &&
          (fromJson? (α := BlockOccurrence) container.data).toOption.any
            (fun occurrence => #[label, codeLabel, `blank_statement_only_proof].contains occurrence.label &&
              !occurrence.isProof) then
        .other container #[.other { name := `blankStatementBody } #[]]
      else .other container (contents.map go))
  let (blocks, state) ← Informal.traverseManualBlocks blocks (model.withExtensions impls)
  let files ← PreviewManifest.buildPreviewDataFiles impls (fun msg => throw (IO.userError msg))
    (PreviewManifest.PreparedPreviewState.prepare state)
  let index := PreviewManifest.PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache
  -- A code-only statement still owns metadata even when the proof is a
  -- better default preview. Without either prose or code, the proof owns both.
  for (node, primary) in #[(label, statementKey), (codeLabel, codeKey),
      (`blank_statement_only_proof, PreviewCache.proofKey `blank_statement_only_proof)] do
    unless (files.manifest.findPrimaryQueryableEntry? node.toString).any (·.key == primary) do
      throw <| IO.userError s!"Incorrect primary metadata resource for {node}"
  unless index.resolves statementKey && index.resolves proofKey &&
      index.defaultKey? label == PreviewKey.ofString? proofKey &&
      index.facetKey? label .statement == PreviewKey.ofString? statementKey &&
      index.facetKey? label .proof == PreviewKey.ofString? proofKey &&
      index.defaultKey? codeLabel == PreviewKey.ofString? codeKey do
    throw <| IO.userError "Prepared default or exact-facet availability disagreed with rendered bodies"
  for key in #[statementKey, codeKey] do
    unless (files.manifest.findEntry? key).any (fun entry =>
        entry.codeOnlyPreview && !entry.leanCodePreviewKeys.isEmpty &&
          entry.leanCodePreviewKeys.all index.resolves) do
      throw <| IO.userError s!"Missing same-facet Lean fallback for {key}"
  let some graph := files.graphs[0]? | throw <| IO.userError "Missing fallback graph"
  unless (graph.nodes.find? (·.label == label)).any (fun node =>
      node.previewKey == PreviewKey.ofString? proofKey) &&
      graph.variants.any (·.previewKeyByNodeId.contains (Graph.graphNodeSvgId label, proofKey)) do
    throw <| IO.userError "Prepared graph and variants did not select the available proof"
  let some embedded := (← previewBodyHtml? files (PreviewCache.statementKey `embedded_graph_body))
    | throw <| IO.userError "Missing theorem preview whose body is an embedded graph"
  let some afterTag := (embedded.splitOn "class=\"bp-graph-data\">")[1]?
    | throw <| IO.userError "The theorem preview did not resolve the deferred graph"
  let .ok embeddedGraph := Json.parse (afterTag.splitOn "</script>").head! >>= fromJson? (α := Graph.GraphData)
    | throw <| IO.userError "Could not decode the embedded graph in the theorem preview"
  unless toJson embeddedGraph == toJson graph && !hasSubstr embedded "verso-blueprint-graph-ref" &&
      hasSubstr embedded "data-bp-graph-direction=\"LR\"" &&
      hasSubstr embedded "data-bp-graph-default-preview-mode=\"hover\"" &&
      hasSubstr embedded "data-bp-graph-default-preview-placement=\"anchored\"" do
    throw <| IO.userError "The theorem preview must use the finalized graph and its available proof target"
  -- The statement anchor survives even when only the proof has a resource.
  let reader := files.manifest.index
  let blank := `blank_statement_only_proof
  let some row := reader.findNodeRow? blank.toString | throw <| IO.userError "Missing blank statement"
  let some (.anchor title href) := row.reference? | throw <| IO.userError "Missing independent anchor"
  let .ok live := RenderingResolution.reference state blank | throw <| IO.userError "Missing live statement"
  unless title == live.title && href == live.href && href.isSome &&
      href != (reader.primaryEntry? row).bind (·.href) do
    throw <| IO.userError "Blank statement link was replaced by the proof's popup destination"
  let sourceKey := PreviewCache.statementKey `references_blank_statement_with_proof
  let uses := (reader.panels `references_blank_statement_with_proof).uses
  for (target, key) in #[(label, proofKey), (codeLabel, codeKey)] do
    unless uses.any (fun relation =>
        relation.label == target && relation.previewKey == PreviewKey.ofString? key) do
      throw <| IO.userError s!"Persisted relation did not select {key}"
  let some cached := (← previewBodyHtml? files sourceKey) | throw <| IO.userError "Missing cached relation source"
  unless hasSubstr cached s!"data-bp-preview-key=\"{proofKey}\"" &&
      hasSubstr cached s!"data-bp-preview-key=\"{codeKey}\"" &&
      !hasSubstr cached s!"data-bp-preview-key=\"{statementKey}\"" do
    throw <| IO.userError "Deferred references did not distinguish the default from the exact resource"
  let page ← Informal.renderManualBlocksHtmlWithState blocks (files.withPageExtensions impls) state
  let keyAttr := s!"data-bp-preview-key=\"{proofKey}\""
  let summaryAttrs := s!"data-bp-preview-label=\"{label}\" {keyAttr}"
  unless countSubstr page.render keyAttr > countSubstr page.render summaryAttrs &&
      hasSubstr page.render summaryAttrs &&
      !hasSubstr page.render s!"data-bp-preview-key=\"{statementKey}\"" do
    throw <| IO.userError "Prepared summary and inline references did not share the available proof"

#eval show IO Unit from do
  let key := PreviewCache.statementKey `code_without_fragment
  let entry : PreviewManifest.Entry := {
    label := `code_without_fragment, key, targetKind := .block, facet := .statement
    title := "Empty code group", codeOnlyPreview := true, defaultPreview := true }
  let manifest : PreviewManifest.File := { previews := #[entry] }
  let index := PreviewManifest.PreviewArtifactIndex.ofArtifacts manifest {}
  unless !index.resolves key do
    throw <| IO.userError "A code-only preview without members resolved"
  -- Generation selects default previews itself; one that does not resolve fails it.
  let some defaultKey := PreviewKey.ofString? key | throw <| IO.userError "Invalid preview key"
  let selected := PreviewManifest.PreviewArtifactIndex.ofKeys manifest #[]
    (defaultKeysOverride? := some (({} : Lean.NameMap PreviewKey).insert entry.label defaultKey))
  match manifest.finalizePreviewReferences selected with
  | .error message =>
    unless hasSubstr message "the default preview of code_without_fragment does not resolve" &&
        hasSubstr message "is a code-only preview without its Lean code" do
      throw <| IO.userError s!"Unexpected default-preview error: {message}"
  | .ok _ => throw <| IO.userError "A code-only default preview without members passed generation"
  unless (manifest.finalizePreviewReferences index).isOk do
    throw <| IO.userError "A read-back index served an unresolved default"

#eval show IO Unit from do
  -- Duplicate labels where a later default replaces an earlier key, missing
  -- cache bodies, code-only groups, and external markup fallbacks must produce
  -- identical default membership in immediate and deferred resolution.
  let dupLabel := `dup_default_node
  let dupEarlier := PreviewCache.statementKey dupLabel
  let dupLater := PreviewCache.proofKey dupLabel
  let missingBodyLabel := `missing_body_default_node
  let missingBodyValid := PreviewCache.statementKey missingBodyLabel
  let missingBodyBroken := PreviewCache.proofKey missingBodyLabel
  let codeOnlyLabel := `code_only_default_node
  let codeOnlyKey := PreviewCache.statementKey codeOnlyLabel
  let codeMemberKey := "lean-decl:CodeOnly.Witness"
  let brokenCodeLabel := `broken_code_only_default_node
  let brokenCodeKey := PreviewCache.statementKey brokenCodeLabel
  let missingCodeMemberKey := "lean-decl:CodeOnly.MissingBody"
  let extOnlyLabel := `external_markup_default_node
  let extOnlyKey := PreviewSource.externalMarkupKey extOnlyLabel
  let extSupersededLabel := `external_markup_superseded_node
  let extSupersededKey := PreviewSource.externalMarkupKey extSupersededLabel
  let extWinnerKey := PreviewCache.proofKey extSupersededLabel
  let mkEntry (label : Name) (key : String) (targetKind : PreviewManifest.EntryKind := .block)
      (facet : PreviewCache.Facet := .statement) (defaultPreview : Bool := true)
      (codeOnlyPreview : Bool := false) (leanCodePreviewKeys : Array String := #[]) :
      PreviewManifest.Entry := {
    label, key, targetKind, facet, title := key, defaultPreview, codeOnlyPreview, leanCodePreviewKeys
  }
  let mkBody (key : String) : PreviewManifest.HtmlCache.Entry :=
    { key, html := s!"<p>{key}</p>" }
  let files : EmittedFiles := {
    manifest := {
      previews := #[
        mkEntry dupLabel dupEarlier (facet := .statement),
        mkEntry dupLabel dupLater (facet := .proof),
        mkEntry missingBodyLabel missingBodyValid (facet := .statement),
        mkEntry missingBodyLabel missingBodyBroken (facet := .proof),
        mkEntry `CodeOnly.Witness codeMemberKey (targetKind := .leanDecl) (defaultPreview := false),
        mkEntry codeOnlyLabel codeOnlyKey (codeOnlyPreview := true)
          (leanCodePreviewKeys := #[codeMemberKey]),
        mkEntry `CodeOnly.MissingBody missingCodeMemberKey (targetKind := .leanDecl) (defaultPreview := false),
        mkEntry brokenCodeLabel brokenCodeKey (codeOnlyPreview := true)
          (leanCodePreviewKeys := #[missingCodeMemberKey]),
        mkEntry extOnlyLabel extOnlyKey (targetKind := .externalMarkup),
        mkEntry extSupersededLabel extSupersededKey (targetKind := .externalMarkup),
        mkEntry extSupersededLabel extWinnerKey (facet := .proof)
      ]
    }
    htmlCache := {
      entries := #[
        mkBody dupEarlier,
        mkBody dupLater,
        mkBody missingBodyValid,
        mkBody codeMemberKey,
        mkBody extOnlyKey,
        mkBody extSupersededKey,
        mkBody extWinnerKey
      ]
    }
  }
  let index := PreviewManifest.PreviewArtifactIndex.ofArtifacts files.manifest files.htmlCache
  let mustKey (raw : String) : IO PreviewKey := do
    let some key := PreviewKey.ofString? raw | throw <| IO.userError s!"Invalid test key {raw}"
    pure key
  let cases : Array (String × Bool × Bool) := #[
    (dupEarlier, true, false),
    (dupLater, true, true),
    (missingBodyValid, true, true),
    (missingBodyBroken, false, false),
    (codeOnlyKey, true, true),
    (brokenCodeKey, false, false),
    (extOnlyKey, true, true),
    (extSupersededKey, true, false),
    (extWinnerKey, true, true)
  ]
  unless index.defaultKey? dupLabel == PreviewKey.ofString? dupLater &&
      index.defaultKey? missingBodyLabel == PreviewKey.ofString? missingBodyValid &&
      index.defaultKey? codeOnlyLabel == PreviewKey.ofString? codeOnlyKey &&
      index.defaultKey? brokenCodeLabel == none &&
      index.defaultKey? extOnlyLabel == PreviewKey.ofString? extOnlyKey &&
      index.facetKey? extOnlyLabel .statement == PreviewKey.ofString? extOnlyKey &&
      index.defaultKey? extSupersededLabel == PreviewKey.ofString? extWinnerKey do
    throw <| IO.userError "Final defaultKey? map disagreed with expected collision/fallback rules"
  let available := fun key : PreviewKey => index.resolves key.value
  let immediate := PreviewResources.immediate available index.isDefaultKey
  for (raw, expectResolves, expectDefault) in cases do
    let key ← mustKey raw
    unless index.resolves raw == expectResolves && index.isDefaultKey key == expectDefault do
      throw <| IO.userError s!"Membership mismatch for {raw}: resolves={index.resolves raw}, isDefault={index.isDefaultKey key}"
    for defaultOnly in #[false, true] do
      let expectedPresent := if defaultOnly then expectDefault else expectResolves
      let mkChoice (render : PreviewResources.Render) :=
        PreviewResources.select render #[key] (fun k => .text s!"hit:{k.value}") (fun _ => .text "miss") defaultOnly
      let immHtml := (mkChoice immediate).render
      let .ok defHtml := PreviewResources.finish available (mkChoice PreviewResources.deferred) index.isDefaultKey
        | throw <| IO.userError s!"Deferred resolution failed for {raw}"
      let expectedText := if expectedPresent then s!"hit:{raw}" else "miss"
      unless immHtml == expectedText && defHtml.render == expectedText do
        throw <| IO.userError s!"Immediate/deferred mismatch for {raw} (defaultOnly={defaultOnly}): imm={immHtml}, def={defHtml.render}"
  -- Scaling control: build the final default key set once per index across many
  -- entries including duplicate-label overrides, and verify every lookup agrees.
  let count := 2000
  let mut scaleEntries : Array PreviewManifest.Entry := Array.mkEmpty (count + 200)
  let mut scaleBodies : Array PreviewManifest.HtmlCache.Entry := Array.mkEmpty (count + 200)
  let mut expectedTrue : Array PreviewKey := Array.mkEmpty count
  let mut expectedFalse : Array PreviewKey := Array.mkEmpty (count + 200)
  for i in [:count] do
    let label := Name.mkSimple s!"scale_node_{i}"
    let stmtKey := PreviewCache.statementKey label
    scaleEntries := scaleEntries.push (mkEntry label stmtKey (facet := .statement))
    scaleBodies := scaleBodies.push (mkBody stmtKey)
    if i < 200 then
      let proofKey := PreviewCache.proofKey label
      scaleEntries := scaleEntries.push (mkEntry label proofKey (facet := .proof))
      scaleBodies := scaleBodies.push (mkBody proofKey)
      expectedTrue := expectedTrue.push (← mustKey proofKey)
      expectedFalse := expectedFalse.push (← mustKey stmtKey)
    else
      expectedTrue := expectedTrue.push (← mustKey stmtKey)
    expectedFalse := expectedFalse.push (← mustKey s!"absent-scale-{i}")
  let scaleIndex := PreviewManifest.PreviewArtifactIndex.ofArtifacts
    { previews := scaleEntries } { entries := scaleBodies }
  let mut hits := 0
  for key in expectedTrue do
    unless scaleIndex.isDefaultKey key do
      throw <| IO.userError s!"Expected default key hit for {key.value}"
    hits := hits + 1
  for key in expectedFalse do
    if scaleIndex.isDefaultKey key then
      throw <| IO.userError s!"Unexpected default key hit for {key.value}"
  unless hits == count && scaleIndex.defaultKeyValues.size == count do
    throw <| IO.userError s!"Unexpected default key count: hits={hits}, setSize={scaleIndex.defaultKeyValues.size}"
  -- Fixed-probe lookup-only heartbeat scaling control: comparing 64 vs 2,000
  -- defaults over the same 256 probes must stay O(1) per lookup and fail if
  -- `isDefaultKey` rebuilds the set from `defaultKeys` on each call.
  let buildDefaultIndex (n : Nat) : PreviewManifest.PreviewArtifactIndex := Id.run do
    let mut entries : Array PreviewManifest.Entry := Array.mkEmpty (n + 16)
    let mut bodies : Array PreviewManifest.HtmlCache.Entry := Array.mkEmpty (n + 16)
    for i in [:n] do
      let label := Name.mkSimple s!"hb_probe_node_{i}"
      let stmtKey := PreviewCache.statementKey label
      entries := entries.push (mkEntry label stmtKey (facet := .statement))
      bodies := bodies.push (mkBody stmtKey)
      if i < 16 then
        let proofKey := PreviewCache.proofKey label
        entries := entries.push (mkEntry label proofKey (facet := .proof))
        bodies := bodies.push (mkBody proofKey)
    PreviewManifest.PreviewArtifactIndex.ofArtifacts
      { previews := entries } { entries := bodies }
  let smallIndex := buildDefaultIndex 64
  let largeIndex := buildDefaultIndex 2000
  let mut probes : Array PreviewKey := Array.mkEmpty 256
  for i in [:64] do
    let label := Name.mkSimple s!"hb_probe_node_{i}"
    let hitRaw := if i < 16 then PreviewCache.proofKey label else PreviewCache.statementKey label
    let missRaw := if i < 16 then PreviewCache.statementKey label else s!"hb-absent-{i}"
    probes := probes.push (← mustKey hitRaw)
    probes := probes.push (← mustKey hitRaw)
    probes := probes.push (← mustKey missRaw)
    probes := probes.push (← mustKey s!"hb-missing-{i}")
  let measureLookups (idx : PreviewManifest.PreviewArtifactIndex) : IO (Nat × Nat) := do
    let hb0 ← IO.getNumHeartbeats
    let mut found := 0
    for key in probes do
      if idx.isDefaultKey key then
        found := found + 1
    let hb1 ← IO.getNumHeartbeats
    pure (hb1 - hb0, found)
  let (smallHb, smallHits) ← measureLookups smallIndex
  let (largeHb, largeHits) ← measureLookups largeIndex
  unless smallHits == 128 && largeHits == 128 do
    throw <| IO.userError s!"Fixed-probe lookup hit mismatch: small={smallHits}, large={largeHits}"
  unless largeHb <= smallHb * 4 + 4096 do
    throw <| IO.userError
      s!"Default-key lookup heartbeats scaled with index size (64 -> {smallHb}, 2000 -> {largeHb} over {probes.size} probes)"

#docs (Manual) groupEmitterDoc "Group emitter regressions" :=
:::::::
:::group "emitter_shared_group"
Shared emitter group
:::

# First Chapter

:::theorem "emitter_group_one" (parent := "emitter_shared_group")
First emitter group member.
:::

:::theorem "emitter_group_two" (parent := "emitter_shared_group")
Second emitter group member.
:::

# Second Chapter

:::theorem "emitter_group_three" (parent := "emitter_shared_group")
Third emitter group member.
:::

:::theorem "emitter_group_four" (parent := "emitter_shared_group")
Fourth emitter group member.
:::
:::::::

#eval IO.FS.withTempDir fun root => do
  let impls : ExtensionImpls := extension_impls%
  let model : RenderModel := blueprint_render_model%
  let part := groupEmitterDoc.toPart
  -- Two chips per chapter, all four together on the single page. The first
  -- chapter and single page also contain the member we later discard.
  let pages := #[("html-single/index.html", 4, true),
    ("html-multi/First-Chapter/index.html", 2, true),
    ("html-multi/Second-Chapter/index.html", 2, false)]
  let cfg : RenderConfig := {
    features := {}, htmlDepth := 1
    emitHtmlSingle := .immediately, emitHtmlMulti := .immediately }
  let checkTables (destination : System.FilePath) (discardFirst : Bool) : IO Unit := do
    for (rel, members, hasFirst) in pages do
      let page ← IO.FS.readFile (destination / rel)
      let expected := if discardFirst && hasFirst then members - 1 else members
      let chips := countSubstr page "data-bp-relation-current-index="
      let tables := countSubstr page "class=\"bp-relation-table\""
      unless chips == expected && tables == 1 do
        throw <| IO.userError s!"Expected {expected} chips and one table in {destination / rel}, got {chips} and {tables}"
  -- Plain generation must preserve an explicitly supplied Block.informal.toHtml hook.
  let some descriptor := impls.getBlock? ``Informal.Block.informal
    | throw <| IO.userError "Missing Block.informal descriptor"
  let customImpls := impls.insertBlock ``Informal.Block.informal {
    descriptor with toHtml := some fun _ _ _ _ _ => pure (.raw "CUSTOM_PLAIN_BLOCK_MARKER") }
  let plainCfg := { cfg with destination := root / "plain-custom" }
  let (_, plainCode) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMain part (extensionImpls := customImpls)
      (options := []) (config := plainCfg) (model := model)
  unless plainCode == 0 do
    throw <| IO.userError s!"Plain custom-hook generation failed with exit code {plainCode}"
  for (rel, members, _) in pages do
    let page ← IO.FS.readFile (plainCfg.destination / rel)
    unless countSubstr page "CUSTOM_PLAIN_BLOCK_MARKER" == members &&
        countSubstr page "class=\"bp-relation-table\"" == 0 do
      throw <| IO.userError s!"Plain generation dropped custom Block.informal hook in {rel}"
  let ordinaryCfg := { cfg with destination := root / "prepared-ordinary" }
  let (_, ordCode) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData part [] impls (config := ordinaryCfg) (model := model)
  unless ordCode == 0 do
    throw <| IO.userError s!"Prepared ordinary group generation failed with exit code {ordCode}"
  checkTables ordinaryCfg.destination false
  -- A discarding custom wrapper around the first group member must not consume
  -- the page's shared table emission claim for surviving top-level members.
  let hideOnceImpls := impls.insertBlock `hideOnceGroupMember {
    traverse := fun _ _ _ => pure none
    toHtml := some fun _ goB _ _ contents => do
      let _ ← contents.mapM goB
      pure .empty
    toTeX := none }
  let wrapFirst (block : Doc.Block Manual) : Doc.Block Manual :=
    block.rewriteOther
      (fun go container contents => .other container (contents.map go))
      (fun _ go container contents =>
        let wrapped := Doc.Block.other container (contents.map go)
        if container.name == ``Informal.Block.informal then
          match fromJson? (α := BlockOccurrence) container.data with
          | .ok occurrence =>
            if occurrence.label == `emitter_group_one then
              .other { name := `hideOnceGroupMember } #[wrapped]
            else wrapped
          | _ => wrapped
        else wrapped)
  let wrapChapter (chapter : Doc.Part Manual) : Doc.Part Manual :=
    { chapter with content := chapter.content.map wrapFirst }
  let wrappedPart := { part with subParts := part.subParts.map wrapChapter }
  let wrappedCfg := { cfg with destination := root / "prepared-discarded-first" }
  let (_, wrappedCode) ← IO.FS.withIsolatedStreams <|
    PreviewManifest.blueprintMainWithPreviewData wrappedPart [] hideOnceImpls
      (config := wrappedCfg) (model := model)
  unless wrappedCode == 0 do
    throw <| IO.userError s!"Prepared wrapped group generation failed with exit code {wrappedCode}"
  checkTables wrappedCfg.destination true

end Verso.VersoBlueprintTests.BlueprintPreviewResources
