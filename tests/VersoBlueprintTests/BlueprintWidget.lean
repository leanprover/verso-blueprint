/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.FrontierFixture

open Lean Elab Command
open Verso Genre Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintWidget

private def ensure (ok : Bool) (msg : String) : IO Unit :=
  if ok then pure () else throw (IO.userError msg)

private def mkNode (label : Name) (title : String) (parent? : Option Name := none)
    (previewKey? : Option String := none)
    (statementUses : Array Data.UseRef := #[]) : Graph.NodeData := {
  label
  title
  displayLabel := title
  parent := parent?
  previewKey := previewKey?.bind PreviewKey.ofString?
  statementUses
  visual := { fillcolor := "#ffffff" }
}

/-- A bodyless manifest catalog row: the widget reads the project from the catalog, not from graphs. -/
private def mkCatalogRow (label : Name) (title : String) (href? : Option String := none) :
    PreviewManifest.NodeRow := {
  label
  assessment := none
  bodyless := some {
    label, authoredLabel := PreviewManifest.labelString label, title, href := href? }
}

private def mkDiskGraph (nodes : Array Graph.NodeData)
    (groups : Array Relation.GroupMetadata := #[]) : Graph.GraphData :=
  ({ nodes, groupMetadata := groups } : Graph.GraphModel).finish "disk-graph" {}

/-- Formal declaration tagged with `@[blueprint]` to test InfoTree and range centering. -/
@[blueprint "widget.test.formal"]
theorem formalWidgetTest : True := trivial

#docs (Manual) widgetInfoDoc "Widget info fixture" :=
:::::::
:::theorem "widget.test.informal" (uses := "widget.test.formal")
Informal statement for widget testing.
:::

:::proof "widget.test.informal"
Informal proof for widget testing.
:::
:::::::

private def withCapturedInfoTrees (action : CommandElabM α) : CommandElabM (α × Array InfoTree) := do
  let prevTrees := (← getInfoState).trees
  let prevEnabled := (← getInfoState).enabled
  modifyInfoState fun st => { st with enabled := true, trees := PersistentArray.empty }
  try
    let value ← action
    let trees := (← getInfoState).trees.toArray
    return (value, trees)
  finally
    modifyInfoState fun st => { st with enabled := prevEnabled, trees := prevTrees }

private def collectNodeInfos (trees : Array InfoTree) : Array Data.NodeInfo :=
  trees.flatMap fun tree =>
    (tree.deepestNodes fun _ctxt info _arr =>
      match info with
      | .ofCustomInfo ⟨_, data⟩ => data.get? Data.NodeInfo
      | _ => none).toArray

-- Verify `InfoTree` records `Data.NodeInfo` for both `@[blueprint]` and informal directives,
-- and `findCursorNode` resolves cursor positions inside both syntax ranges and formal declaration bodies.
#eval show CommandElabM Unit from do
  let env ← getEnv
  let some formalRanges := Widget.declarationRanges? env ``formalWidgetTest
    | throwError "Missing declaration ranges for formalWidgetTest"
  let fileMap ← getFileMap
  let wrapCtx (tree : InfoTree) : InfoTree :=
    .context (.commandCtx {
      env
      fileMap
      mctx := {}
      currNamespace := .anonymous
      openDecls := []
      options := {}
      ngen := {}
    }) tree
  let formalPos : Lsp.Position := formalRanges.range.toLspRange.end
  -- Build an InfoTree containing a NodeInfo at an unrelated attribute syntax
  -- with `decl? := some ``formalWidgetTest`, verifying declaration-range fallback works.
  let dummyStx := Syntax.missing
  let declTree := wrapCtx <| InfoTree.node
    (.ofCustomInfo {
      stx := dummyStx
      value := Dynamic.mk ({ label := Name.mkSimple "widget.test.formal", decl? := some ``formalWidgetTest } : Data.NodeInfo)
    })
    PersistentArray.empty
  let foundDecl := Widget.findCursorNode env declTree fileMap formalPos
  unless foundDecl == some { label := Name.mkSimple "widget.test.formal", decl? := some ``formalWidgetTest } do
    throwError "Expected declaration-range cursor lookup to find widget.test.formal, got {repr foundDecl}"

  -- Verify syntax-range matching picks the innermost NodeInfo containing the cursor,
  -- and falls back to the enclosing NodeInfo outside the inner range.
  let outerStx := Syntax.atom (.synthetic ⟨0⟩ ⟨100⟩) "outer"
  let innerStx := Syntax.atom (.synthetic ⟨20⟩ ⟨40⟩) "inner"
  let nestedTree := wrapCtx <| InfoTree.node
    (.ofCustomInfo {
      stx := outerStx
      value := Dynamic.mk ({ label := Name.mkSimple "widget.outer" } : Data.NodeInfo)
    })
    (#[InfoTree.node
      (.ofCustomInfo {
        stx := innerStx
        value := Dynamic.mk ({ label := Name.mkSimple "widget.inner" } : Data.NodeInfo)
      })
      PersistentArray.empty].toPArray')
  let synthMap := FileMap.ofString (String.ofList (List.replicate 120 'a'))
  let innerPos := synthMap.utf8PosToLspPos ⟨25⟩
  let outerPos := synthMap.utf8PosToLspPos ⟨5⟩
  unless Widget.findCursorNode env nestedTree synthMap innerPos == some { label := Name.mkSimple "widget.inner" } do
    throwError "Expected deepest nested NodeInfo to win inside inner syntax range"
  unless Widget.findCursorNode env nestedTree synthMap outerPos == some { label := Name.mkSimple "widget.outer" } do
    throwError "Expected outer NodeInfo to win outside inner syntax range"

  -- Verify cursor snapshot predicate: strict at interior command boundaries, inclusive at EOF
  -- (so files without a trailing newline still resolve their final substantive snapshot).
  unless !Widget.snapshotMatchesCursor ⟨100⟩ ⟨40⟩ ⟨40⟩ false &&
      Widget.snapshotMatchesCursor ⟨100⟩ ⟨40⟩ ⟨80⟩ false do
    throwError "Expected interior command boundary to skip previous snapshot and match current snapshot"
  unless Widget.snapshotMatchesCursor ⟨100⟩ ⟨100⟩ ⟨100⟩ false &&
      Widget.snapshotMatchesCursor ⟨100⟩ ⟨100⟩ ⟨100⟩ true do
    throwError "Expected exact EOF without trailing newline to match the final substantive snapshot"

  -- Verify real `@[blueprint]` attribute elaboration emits a `Data.NodeInfo` leaf with `decl?`.
  let (_, attrTrees) ← withCapturedInfoTrees do
    let cmd ← match Parser.runParserCategory (← getEnv) `command
        "@[blueprint \"widget.test.liveAttr\"] theorem liveAttrWidgetTest : True := trivial" with
      | .ok stx => pure stx
      | .error err => throwError "Failed to parse @[blueprint] test command: {err}"
    elabCommand cmd
  let attrInfos := collectNodeInfos attrTrees
  unless attrInfos.any (fun info =>
      info.label == Name.mkSimple "widget.test.liveAttr" &&
      info.decl?.any (fun d => d.getString! == "liveAttrWidgetTest")) do
    throwError "Expected @[blueprint] elaboration to record Data.NodeInfo with decl?; got {repr attrInfos}"

  -- Verify real Verso informal directive elaboration (`:::theorem` / `:::proof`) emits `Data.NodeInfo`.
  let docSource :=
    "#docs (Manual) liveDirectiveInfoDoc \"Directive InfoTree test\" :=\n" ++
    ":::::::\n" ++
    ":::theorem \"widget.test.liveDirective\"\n" ++
    "Live theorem body.\n" ++
    ":::\n" ++
    ":::proof \"widget.test.liveDirective\"\n" ++
    "Live proof body.\n" ++
    ":::\n" ++
    ":::::::\n"
  let (_, docTrees) ← withCapturedInfoTrees do
    let cmd ← match Parser.runParserCategory (← getEnv) `command docSource with
      | .ok stx => pure stx
      | .error err => throwError "Failed to parse #docs directive test command: {err}"
    elabCommand cmd
  let docInfos := collectNodeInfos docTrees
  let liveDirLabel := Name.mkSimple "widget.test.liveDirective"
  unless docInfos.countP (fun info => info.label == liveDirLabel && info.decl?.isNone) == 2 do
    throwError "Expected :::theorem and :::proof elaboration to emit 2 Data.NodeInfo leaves; got {repr docInfos}"

-- Verify live source locations exist in Environment.State for both `@[blueprint]` and informal directives.
#eval show TermElabM Unit from do
  let state := Environment.informalExt.getState (← getEnv)
  let capture ← Realizations.Assessment.run
  let live ← Widget.computeGraphModel state {} (some capture) none
    (.error (.noFileOrDirectory "blueprint-manifest.json" 2 "no such file"))
  let view := Widget.projectGraphView live { pos := { line := 0, character := 0 } }
  unless view.panel.shownNodes > 0 && view.panel.warnings.isEmpty &&
      view.panel.notes.any (fun n => hasSubstr n.message "Showing live nodes only") do
    throwError "Expected the live graph with a note when no manifest has been built"
  let formalLabel := Name.mkSimple "widget.test.formal"
  let informalLabel := Name.mkSimple "widget.test.informal"
  unless (Widget.liveSourceLocation? state formalLabel).isSome do
    throwError "Expected live source location for @[blueprint] node {formalLabel}"
  unless (Widget.liveSourceLocation? state informalLabel).isSome do
    throwError "Expected live source location for informal block node {informalLabel}"

  let env ← getEnv
  let .ok snapshot := capture | throwError "Expected validation to succeed"
  let statements := Widget.localStatements env env.mainModule (some snapshot)
  let some statement := statements.get? formalLabel
    | throwError "Missing statement for the local @[blueprint] declaration"
  unless statement.checked && !statement.blocks.isEmpty &&
      statement.node.externalRefs.any (·.requestName == ``formalWidgetTest) do
    throwError "Expected the verified docstring and its canonical declaration"
  if (statements.get? informalLabel).isSome then
    throwError "An informal directive should not create a declaration preview"
  let unchecked := Widget.localStatements env env.mainModule none
  unless (unchecked.get? formalLabel).any (fun s => !s.checked && s.blocks.isEmpty) do
    throwError "An unverified docstring should not appear as a statement"

  if Widget.inManual env then
    throwError "A local #docs value is not the active module document"
  let page := widgetInfoDoc.toPart
  let (view, _) ← Widget.documentView env "file:///Widget.lean" page (some snapshot) false
  unless view.headings.map (·.title) == #["Theorem", "Proof"] do
    throwError "Expected the live theorem and its adjacent proof"
  let mark (label : Name) (role : OccurrenceRole) : PreviewSource.ManualBlock :=
    .other (Informal.Block.informal { label, role, count := 0, foldProofBlock := true }) #[]
  let external (language : Data.ExternalMarkupLanguage) (display : ExternalMarkupDisplayMode)
      (raw : String) : PreviewSource.ManualBlock :=
    .other (Informal.Block.externalMarkup {
      label := formalLabel, display, markup := { language, slot := "paper", raw } }) #[]
  let hidden := external .tex .hidden "private markup"
  let foreignSource : PreviewSource.ManualBlock :=
    .other (Informal.Block.informalForeignSource {
      label := formalLabel
      origin := `isabelle2025_2
      language := `isabelle
      displayLanguage := "Isabelle"
      target := .definition "HOL.if_True" 1 })
      #[.para #[.text "Foreign source body note"]]
  let proof := mark formalLabel .proof
  let cite : Doc.Inline Manual := .other {
    name := `Informal.Cite.Inline.bpCite
    data := toJson ({ kind := some .page, index := some "12" } : Informal.Cite.CiteInlineData) } #[]
  let blocks := #[.concat #[mark formalLabel .authoredStatement, hidden], foreignSource, proof,
    .para #[.text "Later"], proof, proof, .dl #[⟨#[cite], #[]⟩],
    external .tex .summary "summary payload", external .markdown .summary "summary payload",
    external .tex .source "visible source"]
  let (doc, targets) ← Widget.documentView env "file:///Widget.lean" { page with content := blocks }
    (some snapshot) false
  unless doc.headings.map (·.title) == #["Theorem", "Proof", "Proof of widget.test.formal", "Proof"] &&
      doc.headings[1]?.any (·.folded) && doc.page.content.size == blocks.size do
    throwError "Expected transparent concatenations and distinct adjacent and detached proof headings"
  unless doc.headings[0]?.any (fun h => h.decls.any (·.canReveal)) && targets.any (·.isSome) &&
      doc.headings[1]?.any (·.decls.isEmpty) do
    throwError "Expected declaration navigation only on the statement"
  let wire := (Widget.writeDocumentJson doc).compress
  unless hasSubstr wire "p. 12" do
    throwError "Expected the citation locator in a description term"
  unless hasSubstr wire "HOL.if_True" && hasSubstr wire "Foreign source body note" do
    throwError "Expected foreign_source target summary and authored body in document preview"
  unless hasSubstr wire "External TeX markup (paper)" &&
      hasSubstr wire "External Markdown markup (paper)" && hasSubstr wire "visible source" do
    throwError "Expected language and slot in markup summaries, and source in source mode"
  if hasSubstr wire "private markup" || hasSubstr wire "summary payload" then
    throwError "Hidden and summary modes should not send raw markup to the Infoview"

-- Verify merge semantics, empty-state gating, capture-error fallback, multi-graph warnings,
-- live-preferred navigation locations, URI encoding, DiskGraphSnapshot projection, manifest
-- path fallback, and manifest caching.
#eval show IO Unit from do
  let liveLabel := Name.mkSimple "widget.live"
  let forwardLabel := Name.mkSimple "widget.forward"
  let diskOnlyLabel := Name.mkSimple "widget.diskOnly"
  let unresolvedDiskLabel := Name.mkSimple "widget.unresolvedDisk"
  let groupLabel := Name.mkSimple "widget.group"

  let liveModel : Graph.GraphModel := {
    nodes := #[
      mkNode liveLabel "Live Title" (parent? := some groupLabel)
        (statementUses := #[{ label := forwardLabel }]),
      mkNode forwardLabel "Unresolved Forward"
    ]
    groupMetadata := #[{ label := groupLabel, title := "Live Group Title", declared := true }]
  }
  let diskGraph := mkDiskGraph #[
    mkNode liveLabel "Stale Disk Title" (parent? := some groupLabel),
    mkNode forwardLabel "Complete Disk Forward" (previewKey? := some "statement:widget.forward"),
    mkNode diskOnlyLabel "Disk Only Node" (previewKey? := some "statement:widget.diskOnly"),
    mkNode unresolvedDiskLabel "Unresolved Module Disk Node"
  ] #[{ label := groupLabel, title := "Disk Group Title", declared := true }]

  let importedMods : NameSet := ({} : NameSet).insert `CurrentMod
  let modOfNode? (node : Graph.NodeData) : IO (Option Name) :=
    if node.label == liveLabel then pure (some `CurrentMod)
    else if node.label == forwardLabel || node.label == diskOnlyLabel then pure (some `OtherMod)
    else pure none

  let merged ← Widget.mergeGraphModelWith diskGraph.toModel liveModel importedMods modOfNode?
  let titleOf (label : Name) := (merged.nodes.find? (·.label == label)).map (·.title)
  ensure (titleOf liveLabel == some "Live Title")
    s!"Live node in imported closure must beat disk copy; got {titleOf liveLabel}"
  ensure (titleOf forwardLabel == some "Complete Disk Forward")
    s!"Disk node outside imported closure must replace live forward ref; got {titleOf forwardLabel}"
  ensure (titleOf diskOnlyLabel == some "Disk Only Node")
    s!"Disk node outside imported closure must be included; got {titleOf diskOnlyLabel}"
  ensure (titleOf unresolvedDiskLabel == some "Unresolved Module Disk Node")
    s!"Disk node with unresolvable module must be kept when absent from live; got {titleOf unresolvedDiskLabel}"
  ensure ((merged.groupMetadata.find? (·.label == groupLabel)).map (·.title) == some "Live Group Title")
    "Live group metadata must take precedence over disk group metadata"

  -- Empty live + missing manifest: quiet empty state (no warnings, no notes, no graph).
  let emptyModel ← Widget.computeGraphModel {} importedMods none none
    (.error (.noFileOrDirectory "_out/site/html-multi/-verso-data/blueprint-manifest.json" 2 "no such file"))
  let emptyPayload := Widget.projectGraphView emptyModel { pos := { line := 0, character := 0 } }
  ensure (emptyPayload.panel.shownNodes == 0 && emptyPayload.panel.warnings.isEmpty && emptyPayload.panel.notes.isEmpty && emptyPayload.dot.isEmpty)
    s!"Empty non-Blueprint file with missing manifest must be quiet; got warnings={emptyPayload.panel.warnings}"

  let disabled := ({ docVersion := 17 } : Widget.GraphView).toRpcJson
  ensure ((disabled.getObjValAs? Nat "docVersion").toOption == some 17 &&
      (disabled.getObjVal? "panel").toOption == some .null)
    "An empty graph response must retain the document version and avoid loading the panel"

  -- The manifest disappeared between stat and read.
  let dummyStamp : Widget.ManifestStamp := { modified := { sec := 1, nsec := 0 }, byteSize := 42 }
  let missingManifestModel ← Widget.computeGraphModel {} importedMods none (some dummyStamp)
    (.error (.noFileOrDirectory "_out/site/html-multi/-verso-data/blueprint-manifest.json" 2 "no such file"))
  let missingManifestPayload := Widget.projectGraphView missingManifestModel { pos := { line := 0, character := 0 } }
  ensure (missingManifestPayload.panel.warnings.isEmpty && missingManifestPayload.panel.notes.size == 1 &&
      missingManifestPayload.panel.notes.any (fun n => hasSubstr n.message "Showing live nodes only"))
    s!"Missing manifest must emit a muted note rather than a warning; got warnings={missingManifestPayload.panel.warnings}, notes={missingManifestPayload.panel.notes.size}"

  -- Empty live + existing unreadable manifest: must surface the error warning.
  let corruptModel ← Widget.computeGraphModel {} importedMods none (some dummyStamp)
    (.error (IO.userError "invalid JSON"))
  let corruptPayload := Widget.projectGraphView corruptModel { pos := { line := 0, character := 0 } }
  ensure (corruptPayload.panel.shownNodes == 0 && corruptPayload.panel.warnings.size == 1 &&
      hasSubstr corruptPayload.panel.warnings[0]! "invalid JSON")
    "Corrupt manifest on disk must surface an explicit warning"

  -- Failed live capture + valid disk manifest: degrades cleanly to the disk project + warning,
  -- and omits web-page `URL=` hrefs via `toDotWith (includeLinks := false)`.
  let linkedDiskGraph := mkDiskGraph #[{ mkNode diskOnlyLabel "Linked Disk" with href := some "chap.html#disk" }]
  let manifestFile : PreviewManifest.File := {
    nodes := #[mkCatalogRow diskOnlyLabel "Linked Disk" (some "chap.html#disk")] }
  let degradedModel ← Widget.computeGraphModel {} importedMods
    (some (.error #[{ code := "capture-failed", subject := "widget.test", message := "broken source" }]))
    (some dummyStamp) (.ok (Widget.DiskGraphSnapshot.ofFile manifestFile))
  let degradedPayload := Widget.projectGraphView degradedModel { pos := { line := 0, character := 0 } }
  ensure (degradedPayload.panel.shownNodes > 0 && !degradedPayload.dot.isEmpty &&
      !hasSubstr degradedPayload.dot "URL=" &&
      degradedPayload.panel.warnings.any (hasSubstr · "capture-failed"))
    "Failed live capture must degrade to disk graph (without web URL= links) with capture diagnostic warning"

  -- Verify `GraphModel.toDotWith` keeps links by default and omits them when `includeLinks := false`.
  let linkedModel := linkedDiskGraph.toModel
  ensure (hasSubstr (linkedModel.toDotWith { direction := .TB }) "URL=\"chap.html#disk\"")
    "Expected GraphModel.toDotWith to emit URL= links by default"
  ensure (!hasSubstr (linkedModel.toDotWith { direction := .TB } (includeLinks := false)) "URL=")
    "Expected GraphModel.toDotWith (includeLinks := false) to omit URL= links"

  -- These classes track the semantic status, independent of inline light colors.
  let statuses : Array Graph.NodeData := #[
    { mkNode `plain "Plain" with statementStatus := .unassessed },
    { mkNode `blocked "Blocked" with statementStatus := .blocked, proofStatus := .none },
    { mkNode `ready "Ready" with statementStatus := .ready, proofStatus := .incomplete },
    { mkNode `checked "Checked" with statementStatus := .formalized, proofStatus := .formalized },
    { mkNode `done "Done" with statementStatus := .formalized, proofStatus := .formalizedWithAncestors },
    { mkNode `missing "Missing" with warnings := { unknownRef := true } }
  ]
  let model : Graph.GraphModel := { nodes := statuses }
  let dot := (Widget.projectGraphView { model } { pos := { line := 0, character := 0 } }).dot
  for cls in #["vbp-unassessed vbp-neutral", "vbp-blocked vbp-neutral", "vbp-ready vbp-incomplete",
               "vbp-checked vbp-complete", "vbp-checked vbp-dependencies", "vbp-unknown"] do
    ensure (hasSubstr dot s!"class=\"{cls}\"") s!"Missing widget graph class {cls}"
  ensure (!hasSubstr (model.toDotWith {}) "class=") "Widget styles must stay out of standalone DOT"

  -- Manifest with 0 graphs derives the full project GraphModel from `nodes`, `groups`, and `frontier.uses`,
  -- including statement/proof edges, bodyless nodes, group metadata, and unknown-reference placeholders.
  let mfDef := Name.mkSimple "manifest.def"
  let mfThm := Name.mkSimple "manifest.thm"
  let mfMissing := Name.mkSimple "manifest.missing"
  let mfGroup := Name.mkSimple "manifest.group"
  let mkFrontierEdge (srcNode srcRole dstNode : Name) (defaultVisible : Bool := true) :
      Informal.Frontier.UseEdge := fixtureUseEdge srcNode srcRole dstNode defaultVisible
        (missingNode := dstNode == mfMissing)
  let zeroGraphManifest : PreviewManifest.File := {
    nodes := #[
      {
        label := mfDef
        primaryKey := some "statement:manifest.def"
        assessment := none
      },
      {
        label := mfThm
        primaryKey := none
        bodyless := some {
          label := mfThm
          title := "Bodyless Theorem"
          kind := some .theorem
          parent := some mfGroup
        }
        assessment := none
      }
    ]
    previews := #[
      {
        key := "statement:manifest.def"
        targetKind := .block
        label := mfDef
        facet := .statement
        title := "Manifest Def"
        displayLabel := some "Definition 1"
        kind := some .definition
        parent := some mfGroup
      }
    ]
    groups := #[{ label := mfGroup, title := "Manifest Group", declared := true }]
    frontier := fixtureSnapshot {
      uses := #[
        mkFrontierEdge mfThm `statement mfDef true,
        mkFrontierEdge mfThm `proof mfMissing true,
        mkFrontierEdge mfThm `statement (Name.mkSimple "manifest.hidden") false
      ]
    }
  }
  let derivedModel := zeroGraphManifest.toGraphModel
  ensure (derivedModel.nodes.size == 3)
    s!"Expected 0-graph manifest projection to produce 3 nodes (def, thm, unknownRef); got {derivedModel.nodes.map (·.label)}"
  let some thmNode := derivedModel.nodes.find? (·.label == mfThm)
    | throw (IO.userError "Missing bodyless theorem in File.toGraphModel")
  ensure (thmNode.title == "Bodyless Theorem" && thmNode.parent == some mfGroup &&
      thmNode.statementUses.map (·.label) == #[mfDef] &&
      thmNode.proofUses.map (·.label) == #[mfMissing])
    s!"Unexpected theorem projection from 0-graph manifest: {repr thmNode}"
  let some missingNode := derivedModel.nodes.find? (·.label == mfMissing)
    | throw (IO.userError "Expected unknownRef placeholder for unresolved frontier target")
  ensure missingNode.warnings.unknownRef
    "Expected unresolved frontier target to carry unknownRef warning flag"
  ensure (derivedModel.groupMetadata.map (·.label) == #[mfGroup])
    "Expected group metadata to carry through File.toGraphModel"

  let zeroGraphModel ← Widget.computeGraphModel {} importedMods none (some dummyStamp)
    (.ok (Widget.DiskGraphSnapshot.ofFile zeroGraphManifest))
  let zeroGraphPayload := Widget.projectGraphView zeroGraphModel { pos := { line := 0, character := 0 } }
  ensure (zeroGraphPayload.panel.shownNodes > 0 && zeroGraphPayload.panel.totalNodes == 3 && zeroGraphPayload.panel.warnings.isEmpty)
    s!"0-graph manifest must render derived project graph without warnings; got total={zeroGraphPayload.panel.totalNodes}, warnings={zeroGraphPayload.panel.warnings}"

  -- Live source location takes precedence over stale manifest location; disk-only falls back to projected snapshot.
  let liveLoc : Data.SourceLocation := {
    path := "/tmp/dir with space/LiveFile.lean"
    range := { start := { line := 10, character := 2 }, «end» := { line := 10, character := 20 } }
  }
  let newerLiveLoc : Data.SourceLocation := {
    path := "/tmp/NewerFile.lean"
    range := { start := { line := 99, character := 0 }, «end» := { line := 99, character := 5 } }
  }
  let staleLoc : Data.SourceLocation := {
    path := "/tmp/StaleFile.lean"
    range := { start := { line := 1, character := 0 }, «end» := { line := 1, character := 5 } }
  }
  let diskLoc : Data.SourceLocation := {
    path := "/tmp/Disk File #1.lean"
    range := { start := { line := 7, character := 0 }, «end» := { line := 7, character := 12 } }
  }
  -- `factRecords` is newest-first; earliest record (`liveLoc`) should win in O(N + M) index.
  let locState : Environment.State := {
    factRecords := [
      {
        id := { moduleName := `CurrentMod, producer := `blueprint.attribute, subject := `t2, site := 1, slot := 0 }
        label := liveLabel
        priority := none
        source := some newerLiveLoc
      },
      {
        id := { moduleName := `CurrentMod, producer := `blueprint.attribute, subject := `t1, site := 0, slot := 0 }
        label := liveLabel
        priority := none
        source := some liveLoc
      }
    ]
  }
  let locManifest : PreviewManifest.File := {
    previews := #[
      {
        key := "statement:widget.live"
        targetKind := .block
        label := liveLabel
        facet := .statement
        title := "Live"
        sourceLocation := .found staleLoc
      },
      {
        key := "statement:widget.diskOnly"
        targetKind := .block
        label := diskOnlyLabel
        facet := .statement
        title := "Disk"
        sourceLocation := .found diskLoc
      }
    ]
  }
  let diskSnap := Widget.DiskGraphSnapshot.ofFile locManifest
  let locs ← Widget.collectNodeLocations locState (some diskSnap) #[
    mkNode liveLabel "Live" (previewKey? := some "statement:widget.live"),
    mkNode diskOnlyLabel "Disk" (previewKey? := some "statement:widget.diskOnly")
  ]
  let locOf (label : Name) := (locs.find? (·.1 == label)).map (·.2)
  ensure (locOf liveLabel == some (System.Uri.pathToUri liveLoc.path, liveLoc.range))
    s!"Expected earliest live source location to beat stale manifest location; got {repr (locOf liveLabel)}"
  ensure (locOf diskOnlyLabel == some (System.Uri.pathToUri diskLoc.path, diskLoc.range))
    s!"Expected disk node to use projected manifest location; got {repr (locOf diskOnlyLabel)}"
  let encodedUri ← Widget.sourceLocationToUri diskLoc
  ensure (hasSubstr encodedUri "%20" && hasSubstr encodedUri "%23")
    s!"Expected URI escaping for spaces and '#', got {encodedUri}"
  -- Two-package same-filename control: a module-qualified relative path (`src/Main.lean`)
  -- resolves via the owning module's `.olean` package root rather than consumer's `cwd`.
  let producerTmp : System.FilePath := "/tmp" / s!"vbp-widget-producer-{← IO.monoNanosNow}"
  let producerMain := producerTmp / "src" / "Main.lean"
  let producerOleanDir := producerTmp / ".lake" / "build" / "lib" / "lean"
  let savedSearchPath ← Lean.searchPathRef.get
  try
    IO.FS.createDirAll (producerTmp / "src")
    IO.FS.createDirAll producerOleanDir
    IO.FS.writeFile producerMain "-- producer main\n"
    IO.FS.writeFile (producerOleanDir / "ProducerWidgetMod.olean") ""
    Lean.searchPathRef.set (producerOleanDir :: savedSearchPath)
    let modRelLoc : Informal.Data.SourceLocation := {
      path := "src/Main.lean"
      range := diskLoc.range
    }
    let modUri ← Widget.sourceLocationToUri? modRelLoc (some `ProducerWidgetMod)
    let expectedProducerUri := System.Uri.pathToUri (← IO.FS.realPath producerMain)
    ensure (modUri == some expectedProducerUri)
      s!"Expected module-aware URI resolution for imported module: expected {expectedProducerUri}, got {repr modUri}"
    -- When an explicit imported module owner's source cannot be located, omit the
    -- navigation target rather than falling back to an unrelated same-named file in `cwd`.
    let existingLocalLoc : Informal.Data.SourceLocation := {
      path := "lakefile.lean"
      range := diskLoc.range
    }
    let missingOwnerUri ← Widget.sourceLocationToUri? existingLocalLoc (some `MissingImportedOwnerModule)
    ensure missingOwnerUri.isNone
      s!"Expected missing imported owner to omit URI rather than falling back to cwd, got {repr missingOwnerUri}"
    -- When a producer `.olean` identifies the owning package root, missing producer source
    -- must return `none` even when an unrelated file with the same module name exists in
    -- the consumer workspace (`cwd` or `LEAN_SRC_PATH`).
    IO.FS.writeFile (producerOleanDir / "lakefile.olean") ""
    let shadowedCwdUri ← Widget.sourceLocationToUri? existingLocalLoc (some `lakefile)
    ensure shadowedCwdUri.isNone
      s!"Expected owned producer `.olean` with missing source to reject consumer cwd shadow, got {repr shadowedCwdUri}"
    IO.FS.createDirAll (producerOleanDir / "VersoBlueprint")
    IO.FS.writeFile (producerOleanDir / "VersoBlueprint" / "RuntimeCache.olean") ""
    let srcShadowLoc : Informal.Data.SourceLocation := {
      path := "src/VersoBlueprint/RuntimeCache.lean"
      range := diskLoc.range
    }
    let shadowedSrcUri ← Widget.sourceLocationToUri? srcShadowLoc (some `VersoBlueprint.RuntimeCache)
    ensure shadowedSrcUri.isNone
      s!"Expected owned producer `.olean` with missing source to reject consumer src shadow, got {repr shadowedSrcUri}"
    -- Materialized `.olean` with existing namespace directory but missing leaf `.lean` file
    -- must return `none` rather than synthesizing a nonexistent path.
    IO.FS.createDirAll (producerOleanDir / "R4SourceLess")
    IO.FS.writeFile (producerOleanDir / "R4SourceLess" / "Chapter.olean") ""
    IO.FS.createDirAll (producerTmp / "src" / "R4SourceLess")
    let missingLeaf? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [producerTmp / "src"] `R4SourceLess.Chapter "R4SourceLess/Chapter.lean"
    ensure missingLeaf?.isNone
      s!"Expected nonexistent leaf source file under existing namespace dir to return none, got {repr missingLeaf?}"
    -- Without a materialized `.olean`, ambiguous candidates across two source roots must
    -- return `none` rather than silently selecting whichever root comes first.
    let twinConsumerSrc := producerTmp / "twin-consumer" / "src"
    let twinProducerSrc := producerTmp / "twin-producer" / "src"
    IO.FS.createDirAll twinConsumerSrc
    IO.FS.createDirAll twinProducerSrc
    IO.FS.writeFile (twinConsumerSrc / "R4Twin.lean") "-- consumer twin\n"
    IO.FS.writeFile (twinProducerSrc / "R4Twin.lean") "-- producer twin\n"
    let ambiguousTwin? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [twinConsumerSrc, twinProducerSrc] `R4Twin "src/R4Twin.lean"
    ensure ambiguousTwin?.isNone
      s!"Expected ambiguous un-owned source candidates to return none, got {repr ambiguousTwin?}"
    -- An existing `.olean` namespace directory WITHOUT the leaf `.olean` file must not
    -- establish ownership: ambiguous roots still return `none`, and a unique external
    -- producer root is still resolved.
    IO.FS.createDirAll (producerOleanDir / "R5MissingOlean")
    let r5ProdSrc := producerTmp / "r5-prod-src"
    let r5ConsSrc := producerTmp / "r5-cons-src"
    IO.FS.createDirAll (r5ProdSrc / "R5MissingOlean")
    IO.FS.createDirAll (r5ConsSrc / "R5MissingOlean")
    IO.FS.writeFile (r5ProdSrc / "R5MissingOlean" / "Chapter.lean") "-- prod\n"
    let r5Unique? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r5ProdSrc] `R5MissingOlean.Chapter "R5MissingOlean/Chapter.lean"
    let expectedR5Prod ← IO.FS.realPath (r5ProdSrc / "R5MissingOlean" / "Chapter.lean")
    ensure (r5Unique? == some expectedR5Prod)
      s!"Expected missing leaf .olean not to block unique producer source: expected {expectedR5Prod}, got {repr r5Unique?}"
    IO.FS.writeFile (r5ConsSrc / "R5MissingOlean" / "Chapter.lean") "-- cons\n"
    let r5Ambiguous? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r5ConsSrc, r5ProdSrc] `R5MissingOlean.Chapter "R5MissingOlean/Chapter.lean"
    ensure r5Ambiguous?.isNone
      s!"Expected missing leaf .olean with two matching roots to stay ambiguous, got {repr r5Ambiguous?}"
    -- With a real `.olean`, configured source roots inside the owner package must take
    -- precedence over an unrelated same-named file directly at the package root.
    IO.FS.createDirAll (producerOleanDir / "R5SrcRoot")
    IO.FS.writeFile (producerOleanDir / "R5SrcRoot" / "Chapter.olean") ""
    IO.FS.createDirAll (producerTmp / "R5SrcRoot")
    IO.FS.createDirAll (producerTmp / "src" / "R5SrcRoot")
    IO.FS.writeFile (producerTmp / "R5SrcRoot" / "Chapter.lean") "-- wrong root file\n"
    let r5RealSrc := producerTmp / "src" / "R5SrcRoot" / "Chapter.lean"
    IO.FS.writeFile r5RealSrc "-- real src/ file\n"
    let r5Preferred? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [producerTmp / "src"] `R5SrcRoot.Chapter "R5SrcRoot/Chapter.lean"
    let expectedR5Real ← IO.FS.realPath r5RealSrc
    ensure (r5Preferred? == some expectedR5Real)
      s!"Expected configured src root to win over package-root decoy: expected {expectedR5Real}, got {repr r5Preferred?}"
    -- Custom Lake `buildDir = ".custom-build"` with `srcDir = "src"` (both `lakefile.toml`
    -- and `lakefile.lean`) must resolve ownership to the package root rather than `.custom-build`,
    -- while still rejecting an unrelated consumer shadow outside the package.
    let r6Pkg := producerTmp / "r6-custom-pkg"
    let r6BuildOleanDir := r6Pkg / ".custom-build" / "lib" / "lean"
    let r6SrcDir := r6Pkg / "src"
    let r6SrcFile := r6SrcDir / "R6Module.lean"
    let r6ShadowDir := producerTmp / "r6-unrelated-consumer" / "src"
    IO.FS.createDirAll r6BuildOleanDir
    IO.FS.createDirAll r6SrcDir
    IO.FS.createDirAll r6ShadowDir
    IO.FS.writeFile (r6Pkg / "lakefile.toml") "name = \"r6pkg\"\nbuildDir = \".custom-build\"\n"
    IO.FS.writeFile (r6BuildOleanDir / "R6Module.olean") ""
    IO.FS.writeFile (r6BuildOleanDir / "R6MissingSrc.olean") ""
    IO.FS.writeFile r6SrcFile "-- r6 custom buildDir module\n"
    IO.FS.writeFile (r6ShadowDir / "R6Module.lean") "-- unrelated shadow\n"
    IO.FS.writeFile (r6ShadowDir / "R6MissingSrc.lean") "-- unrelated missing-src shadow\n"
    Lean.searchPathRef.set (r6BuildOleanDir :: producerOleanDir :: savedSearchPath)
    let r6Resolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r6ShadowDir, r6SrcDir] `R6Module "src/R6Module.lean"
    let expectedR6 ← IO.FS.realPath r6SrcFile
    ensure (r6Resolved? == some expectedR6)
      s!"Expected custom buildDir package to resolve its own src/R6Module.lean: expected {expectedR6}, got {repr r6Resolved?}"
    let r6Missing? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r6ShadowDir, r6SrcDir] `R6MissingSrc "src/R6MissingSrc.lean"
    ensure r6Missing?.isNone
      s!"Expected custom buildDir package with missing source to reject unrelated shadow, got {repr r6Missing?}"
    -- Out-of-tree `buildDir := compiledArtifacts` (computed constant in `lakefile.lean`),
    -- with a second package mentioning the same path only inside a Lean block comment.
    -- Reversing `LEAN_SRC_PATH` must still resolve the true producer file.
    let r6LeanPkg := producerTmp / "r6-lean-pkg"
    let r6CommentShadowPkg := producerTmp / "r6-comment-shadow-pkg"
    let r6ExtBuildOleanDir := producerTmp / "r6-ext-build" / "lib" / "lean"
    let r6LeanSrcDir := r6LeanPkg / "src"
    let r6CommentSrcDir := r6CommentShadowPkg / "src"
    let r6LeanFile := r6LeanSrcDir / "R6LeanMod.lean"
    let r6CommentShadowFile := r6CommentSrcDir / "R6LeanMod.lean"
    IO.FS.createDirAll r6ExtBuildOleanDir
    IO.FS.createDirAll r6LeanSrcDir
    IO.FS.createDirAll r6CommentSrcDir
    IO.FS.writeFile (r6LeanPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "def compiledArtifacts : System.FilePath := \"../r6-ext-build\"\n" ++
      "package r6lean where\n  buildDir := compiledArtifacts\n"
    IO.FS.writeFile (r6CommentShadowPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "/- buildDir := \"../r6-ext-build\" -/\n" ++
      "package r6shadow where\n"
    IO.FS.writeFile (r6ExtBuildOleanDir / "R6LeanMod.olean") ""
    IO.FS.writeFile r6LeanFile "-- r6 out-of-tree buildDir\n"
    IO.FS.writeFile r6CommentShadowFile "-- r6 commented shadow\n"
    Lean.searchPathRef.set (r6ExtBuildOleanDir :: r6BuildOleanDir :: producerOleanDir :: savedSearchPath)
    let expectedR6Lean ← IO.FS.realPath r6LeanFile
    let r6Forward? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r6LeanSrcDir, r6CommentSrcDir] `R6LeanMod "src/R6LeanMod.lean"
    let r6Reversed? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r6CommentSrcDir, r6LeanSrcDir] `R6LeanMod "src/R6LeanMod.lean"
    ensure (r6Forward? == some expectedR6Lean && r6Reversed? == some expectedR6Lean)
      s!"Expected evaluated lakefile.lean buildDir to ignore block comment and be order-independent: expected {expectedR6Lean}, forward={repr r6Forward?}, reversed={repr r6Reversed?}"
    -- Deep nested `srcDir` (> 8 directories below `lakefile.toml`) with out-of-tree `buildDir`
    let r7DeepPkg := producerTmp / "r7-deep-pkg"
    let r7DeepBuildOleanDir := producerTmp / "r7-deep-artifacts" / "lib" / "lean"
    let r7DeepSrcDir := r7DeepPkg / "a" / "b" / "c" / "d" / "e" / "f" / "g" / "h" / "i"
    let r7DeepFile := r7DeepSrcDir / "R7DeepMod.lean"
    IO.FS.createDirAll r7DeepBuildOleanDir
    IO.FS.createDirAll r7DeepSrcDir
    IO.FS.writeFile (r7DeepPkg / "lakefile.toml") "name = \"r7deep\"\nbuildDir = \"../r7-deep-artifacts\"\n"
    IO.FS.writeFile (r7DeepBuildOleanDir / "R7DeepMod.olean") ""
    IO.FS.writeFile r7DeepFile "-- r7 deep srcDir\n"
    Lean.searchPathRef.set (r7DeepBuildOleanDir :: r6ExtBuildOleanDir :: r6BuildOleanDir :: producerOleanDir :: savedSearchPath)
    let r7DeepResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r7DeepSrcDir] `R7DeepMod "a/b/c/d/e/f/g/h/i/R7DeepMod.lean"
    let expectedR7Deep ← IO.FS.realPath r7DeepFile
    ensure (r7DeepResolved? == some expectedR7Deep)
      s!"Expected deep srcDir (>8 levels) to walk to lakefile.toml: expected {expectedR7Deep}, got {repr r7DeepResolved?}"
    -- Ambiguous custom buildDir ownership (two packages sharing one buildDir) must return
    -- `none` rather than falling back to a matching source file in a third package.
    let r8AmbigA := producerTmp / "r8-ambig-a"
    let r8AmbigB := producerTmp / "r8-ambig-b"
    let r8Third := producerTmp / "r8-third"
    let r8SharedBuildOleanDir := producerTmp / "r8-shared-build" / "lib" / "lean"
    IO.FS.createDirAll (r8AmbigA / "src")
    IO.FS.createDirAll (r8AmbigB / "src")
    IO.FS.createDirAll (r8Third / "src")
    IO.FS.createDirAll r8SharedBuildOleanDir
    IO.FS.writeFile (r8AmbigA / "lakefile.toml") "name = \"r8a\"\nbuildDir = \"../r8-shared-build\"\n"
    IO.FS.writeFile (r8AmbigB / "lakefile.toml") "name = \"r8b\"\nbuildDir = \"../r8-shared-build\"\n"
    IO.FS.writeFile (r8Third / "lakefile.toml") "name = \"r8c\"\n"
    IO.FS.writeFile (r8SharedBuildOleanDir / "R8Ambig.olean") ""
    IO.FS.writeFile (r8Third / "src" / "R8Ambig.lean") "-- third package decoy\n"
    Lean.searchPathRef.set (r8SharedBuildOleanDir :: savedSearchPath)
    let r8Ambig? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r8AmbigA / "src", r8AmbigB / "src", r8Third / "src"] `R8Ambig "src/R8Ambig.lean"
    ensure r8Ambig?.isNone
      s!"Expected ambiguous buildDir ownership to return none rather than selecting third package, got {repr r8Ambig?}"
    -- Precedence: when both `lakefile.lean` and `lakefile.toml` exist with different `buildDir`s,
    -- match Lake by selecting `lakefile.lean`.
    let r9DualPkg := producerTmp / "r9-dual-pkg"
    let r9LeanBuildOleanDir := r9DualPkg / ".from-lean" / "lib" / "lean"
    let r9DualSrc := r9DualPkg / "src"
    let r9DualFile := r9DualSrc / "R9DualMod.lean"
    IO.FS.createDirAll r9LeanBuildOleanDir
    IO.FS.createDirAll r9DualSrc
    IO.FS.writeFile (r9DualPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\npackage r9dual where\n  buildDir := __dir__ / \".from-lean\"\n"
    IO.FS.writeFile (r9DualPkg / "lakefile.toml") "name = \"r9dual\"\nbuildDir = \".from-toml\"\n"
    IO.FS.writeFile (r9LeanBuildOleanDir / "R9DualMod.olean") ""
    IO.FS.writeFile r9DualFile "-- dual lakefile test\n"
    Lean.searchPathRef.set (r9LeanBuildOleanDir :: savedSearchPath)
    let r9DualResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r9DualSrc] `R9DualMod "src/R9DualMod.lean"
    let expectedR9Dual ← IO.FS.realPath r9DualFile
    ensure (r9DualResolved? == some expectedR9Dual)
      s!"Expected lakefile.lean (__dir__) to take precedence over lakefile.toml: expected {expectedR9Dual}, got {repr r9DualResolved?}"
    -- Built package with `-Koutput=.kcustom` and `__dir__ / dir`: reusing compiled
    -- `.lake/config` preserves both `__dir__` and `-K` options.
    let r9KPkg := producerTmp / "r9-kopt-pkg"
    let r9KSrc := r9KPkg / "src"
    let r9KFile := r9KSrc / "R9KMod.lean"
    IO.FS.createDirAll r9KSrc
    IO.FS.writeFile r9KFile "def r9KVal : Nat := 1\n"
    IO.FS.writeFile (r9KPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "package r9k where\n" ++
      "  buildDir := match get_config? output with\n" ++
      "    | some d => __dir__ / d\n" ++
      "    | none => __dir__ / \".default\"\n" ++
      "@[default_target]\nlean_lib R9KMod where\n  srcDir := \"src\"\n"
    let r9KBuild ← IO.Process.output {
      cmd := "lake"
      args := #["-d", r9KPkg.toString, "-Koutput=.kcustom", "build"]
    }
    ensure (r9KBuild.exitCode == 0) s!"Expected lake -Koutput=.kcustom build to succeed: {r9KBuild.stderr}"
    let r9KOleanDir := r9KPkg / ".kcustom" / "lib" / "lean"
    Lean.searchPathRef.set (r9KOleanDir :: savedSearchPath)
    let r9KResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r9KSrc] `R9KMod "src/R9KMod.lean"
    let expectedR9K ← IO.FS.realPath r9KFile
    ensure (r9KResolved? == some expectedR9K)
      s!"Expected lake -Koutput=.kcustom built package to resolve src/R9KMod.lean: expected {expectedR9K}, got {repr r9KResolved?}"
    -- Stale `lakefile.lean` after a standalone build must NOT rewrite `.lake/config/0/`
    -- or create a `.lock` file during a cold source lookup.
    let r9KCfg0 := r9KPkg / ".lake" / "config" / "0"
    let r9KOleanMetaBefore ← (r9KCfg0 / "lakefile.olean").metadata
    let r9KEntriesBefore := ((← r9KCfg0.readDir).map (·.fileName)).qsort (· < ·)
    IO.FS.writeFile (r9KPkg / "lakefile.lean") <|
      (← IO.FS.readFile (r9KPkg / "lakefile.lean")) ++ "\n-- stale comment\n"
    Informal.RuntimeCache.clear
    let r9KStaleResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r9KSrc] `R9KMod "src/R9KMod.lean"
    let r9KOleanMetaAfter ← (r9KCfg0 / "lakefile.olean").metadata
    let r9KEntriesAfter := ((← r9KCfg0.readDir).map (·.fileName)).qsort (· < ·)
    ensure (r9KStaleResolved? == some expectedR9K &&
        r9KOleanMetaBefore.modified == r9KOleanMetaAfter.modified &&
        r9KEntriesBefore == r9KEntriesAfter)
      s!"Expected cold lookup on stale lakefile.lean to stay read-only and preserve -K buildDir: resolved={repr r9KStaleResolved?}, entriesBefore={r9KEntriesBefore}, entriesAfter={r9KEntriesAfter}"
    -- Two-package consumer+dependency regression: consumer passes `output = ".fromconsumer"`
    -- to a local dependency, whose compiled config lives under `consumer/.lake/config/1/`.
    let r10Prod := producerTmp / "r10-prod"
    let r10Cons := producerTmp / "r10-cons"
    let r10ProdSrc := r10Prod / "src"
    let r10ConsSrc := r10Cons / "src"
    let r10ProdFile := r10ProdSrc / "R10Mod.lean"
    IO.FS.createDirAll r10ProdSrc
    IO.FS.createDirAll r10ConsSrc
    IO.FS.writeFile r10ProdFile "def r10Val : Nat := 1\n"
    IO.FS.writeFile (r10Prod / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "package r10prod where\n" ++
      "  buildDir := match get_config? output with\n" ++
      "    | some d => __dir__ / d\n" ++
      "    | none => __dir__ / \".default\"\n" ++
      "@[default_target]\nlean_lib R10Mod where\n  srcDir := \"src\"\n"
    IO.FS.writeFile (r10ConsSrc / "R10Cons.lean") "import R10Mod\ndef r10ConsVal := r10Val\n"
    IO.FS.writeFile (r10Cons / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "package r10cons where\n" ++
      s!"require r10prod from \"{r10Prod}\" with NameMap.empty.insert `output \".fromconsumer\"\n" ++
      "@[default_target]\nlean_lib R10Cons where\n  srcDir := \"src\"\n"
    let r10Build ← IO.Process.output {
      cmd := "lake"
      args := #["-d", r10Cons.toString, "build"]
    }
    ensure (r10Build.exitCode == 0) s!"Expected two-package lake build to succeed: {r10Build.stderr}"
    let r10ProdOleanDir := r10Prod / ".fromconsumer" / "lib" / "lean"
    Lean.searchPathRef.set (r10ProdOleanDir :: savedSearchPath)
    let r10Resolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r10ProdSrc, r10ConsSrc] `R10Mod "src/R10Mod.lean"
    let expectedR10 ← IO.FS.realPath r10ProdFile
    ensure (r10Resolved? == some expectedR10)
      s!"Expected consumer-supplied dependency option buildDir to resolve producer source: expected {expectedR10}, got {repr r10Resolved?}"
    -- Obsolete `.lake/config/0/lakefile.olean` after switching a package from `lakefile.lean`
    -- to `lakefile.toml` with a different `buildDir` must not override the active TOML config.
    let r11SwitchPkg := producerTmp / "r11-switch-pkg"
    let r11SwitchSrc := r11SwitchPkg / "src"
    let r11SwitchFile := r11SwitchSrc / "R11Switch.lean"
    IO.FS.createDirAll r11SwitchSrc
    IO.FS.writeFile r11SwitchFile "def r11SwitchVal : Nat := 1\n"
    IO.FS.writeFile (r11SwitchPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\npackage r11switch where\n  buildDir := \".old-lean-build\"\n" ++
      "@[default_target]\nlean_lib R11Switch where\n  srcDir := \"src\"\n"
    let r11OldBuild ← IO.Process.output { cmd := "lake", args := #["-d", r11SwitchPkg.toString, "build"] }
    ensure (r11OldBuild.exitCode == 0) s!"Expected initial lean build to succeed: {r11OldBuild.stderr}"
    -- Warm the cache before switching config languages in the same process.
    Lean.searchPathRef.set ((r11SwitchPkg / ".old-lean-build" / "lib" / "lean") :: savedSearchPath)
    let oldLocation ← SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11SwitchSrc] `R11Switch "src/R11Switch.lean"
    ensure (oldLocation == some (← IO.FS.realPath r11SwitchFile))
      "Expected the original Lean config to resolve before the switch"
    IO.FS.removeFile (r11SwitchPkg / "lakefile.lean")
    IO.FS.writeFile (r11SwitchPkg / "lakefile.toml") <|
      "name = \"r11switch\"\nbuildDir = \".new-toml-build\"\ndefaultTargets = [\"R11Switch\"]\n\n[[lean_lib]]\nname = \"R11Switch\"\nsrcDir = \"src\"\n"
    let r11NewBuild ← IO.Process.output { cmd := "lake", args := #["-d", r11SwitchPkg.toString, "build"] }
    ensure (r11NewBuild.exitCode == 0) s!"Expected switched toml build to succeed: {r11NewBuild.stderr}"
    ensure (← (r11SwitchPkg / ".lake" / "config" / "0" / "lakefile.olean").pathExists)
      "Expected obsolete .lake/config/0/lakefile.olean to remain after switching to lakefile.toml"
    Lean.searchPathRef.set ((r11SwitchPkg / ".new-toml-build" / "lib" / "lean") :: savedSearchPath)
    let r11SwitchResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11SwitchSrc] `R11Switch "src/R11Switch.lean"
    let expectedR11Switch ← IO.FS.realPath r11SwitchFile
    ensure (r11SwitchResolved? == some expectedR11Switch)
      s!"Expected active lakefile.toml to override obsolete compiled lakefile.olean: expected {expectedR11Switch}, got {repr r11SwitchResolved?}"
    -- Hyphenated Git dependency (`dep-hyphen`) and copied path dependency (`copy = true`)
    -- with consumer-supplied buildDirs must resolve via Lake's PackageEntry `dirName` / `copy` rules.
    let r11GitSrcRepo := producerTmp / "r11-git-repo"
    let r11CopySrcPkg := producerTmp / "r11-copy-src"
    let r11Cons := producerTmp / "r11-cons"
    IO.FS.createDirAll (r11GitSrcRepo / "src")
    IO.FS.createDirAll (r11CopySrcPkg / "src")
    IO.FS.createDirAll (r11Cons / "src")
    IO.FS.writeFile (r11GitSrcRepo / "src" / "R11GitMod.lean") "def r11GitVal : Nat := 1\n"
    IO.FS.writeFile (r11GitSrcRepo / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\npackage «dep-hyphen» where\n" ++
      "  buildDir := match get_config? output with\n" ++
      "    | some d => __dir__ / d\n" ++
      "    | none => __dir__ / \".default\"\n" ++
      "@[default_target]\nlean_lib R11GitMod where\n  srcDir := \"src\"\n"
    let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "init", "-q", "-b", "main"] }
    let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "config", "user.email", "test@example.invalid"] }
    let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "config", "user.name", "Test"] }
    let _ ← IO.Process.output { cmd := "git", args := #["-C", r11GitSrcRepo.toString, "add", "."] }
    let r11Commit ← IO.Process.output {
      cmd := "git", args := #["-C", r11GitSrcRepo.toString, "commit", "--no-gpg-sign", "-qm", "init"]
    }
    ensure (r11Commit.exitCode == 0) s!"Expected git commit for r11 fixture to succeed: {r11Commit.stderr}"
    IO.FS.writeFile (r11CopySrcPkg / "src" / "R11CopyMod.lean") "def r11CopyVal : Nat := 2\n"
    IO.FS.writeFile (r11CopySrcPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\npackage r11copy where\n" ++
      "  buildDir := match get_config? output with\n" ++
      "    | some d => __dir__ / d\n" ++
      "    | none => __dir__ / \".default\"\n" ++
      "@[default_target]\nlean_lib R11CopyMod where\n  srcDir := \"src\"\n"
    IO.FS.writeFile (r11Cons / "src" / "R11Cons.lean") "import R11GitMod\nimport R11CopyMod\ndef r11All := r11GitVal + r11CopyVal\n"
    IO.FS.writeFile (r11Cons / "lakefile.toml") <|
      "name = \"r11cons\"\ndefaultTargets = [\"R11Cons\"]\n\n" ++
      "[[lean_lib]]\nname = \"R11Cons\"\nsrcDir = \"src\"\n\n" ++
      s!"[[require]]\nname = \"dep-hyphen\"\ngit = \"{r11GitSrcRepo}\"\nrev = \"main\"\noptions = \{ output = \".gitcustom\" }\n\n" ++
      s!"[[require]]\nname = \"r11copy\"\npath = \"{r11CopySrcPkg}\"\ncopy = true\noptions = \{ output = \".copycustom\" }\n"
    let r11ConsBuild ← IO.Process.output { cmd := "lake", args := #["-d", r11Cons.toString, "build"] }
    ensure (r11ConsBuild.exitCode == 0) s!"Expected r11 git+copy consumer build to succeed: {r11ConsBuild.stderr}"
    let r11GitMatDir := r11Cons / ".lake" / "packages" / "dep-hyphen"
    let r11CopyMatDir := r11Cons / ".lake" / "packages" / "r11copy"
    Lean.searchPathRef.set ((r11GitMatDir / ".gitcustom" / "lib" / "lean") ::
      (r11CopyMatDir / ".copycustom" / "lib" / "lean") :: savedSearchPath)
    let r11GitResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11GitMatDir / "src", r11Cons / "src"] `R11GitMod "src/R11GitMod.lean"
    let expectedR11Git ← IO.FS.realPath (r11GitMatDir / "src" / "R11GitMod.lean")
    ensure (r11GitResolved? == some expectedR11Git)
      s!"Expected hyphenated git dep with consumer buildDir to resolve: expected {expectedR11Git}, got {repr r11GitResolved?}"
    let r11CopyResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r11CopyMatDir / "src", r11Cons / "src"] `R11CopyMod "src/R11CopyMod.lean"
    let expectedR11Copy ← IO.FS.realPath (r11CopyMatDir / "src" / "R11CopyMod.lean")
    ensure (r11CopyResolved? == some expectedR11Copy)
      s!"Expected copied path dep with consumer buildDir to resolve: expected {expectedR11Copy}, got {repr r11CopyResolved?}"
    -- Explicit config filename (`lake -f release.lean build`) with custom `buildDir`,
    -- plus custom `leanLibDir := "lean-objects"`.
    let r12RelPkg := producerTmp / "r12-release-pkg"
    let r12RelSrc := r12RelPkg / "src"
    let r12RelFile := r12RelSrc / "R12RelMod.lean"
    IO.FS.createDirAll r12RelSrc
    IO.FS.writeFile r12RelFile "def r12RelVal : Nat := 1\n"
    IO.FS.writeFile (r12RelPkg / "release.lean") <|
      "import Lake\nopen Lake DSL\npackage r12rel where\n  buildDir := \".rel-build\"\n" ++
      "@[default_target]\nlean_lib R12RelMod where\n  srcDir := \"src\"\n"
    let r12RelBuild ← IO.Process.output {
      cmd := "lake", args := #["-d", r12RelPkg.toString, "-f", "release.lean", "build", "R12RelMod"]
    }
    ensure (r12RelBuild.exitCode == 0) s!"Expected lake -f release.lean build to succeed: {r12RelBuild.stderr}"
    Lean.searchPathRef.set ((r12RelPkg / ".rel-build" / "lib" / "lean") :: savedSearchPath)
    let r12RelResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r12RelSrc] `R12RelMod "src/R12RelMod.lean"
    let expectedR12Rel ← IO.FS.realPath r12RelFile
    ensure (r12RelResolved? == some expectedR12Rel)
      s!"Expected explicit -f release.lean config to resolve src/R12RelMod.lean: expected {expectedR12Rel}, got {repr r12RelResolved?}"
    -- Coexisting default `lakefile.toml` (`.dev-build`) alongside compiled `release.olean`
    -- must remain resolvable alongside `.rel-build`.
    IO.FS.writeFile (r12RelPkg / "lakefile.toml") <|
      "name = \"r12rel\"\nbuildDir = \".dev-build\"\ndefaultTargets = [\"R12RelMod\"]\n\n[[lean_lib]]\nname = \"R12RelMod\"\nsrcDir = \"src\"\n"
    let r12DevBuild ← IO.Process.output {
      cmd := "lake", args := #["-d", r12RelPkg.toString, "build", "R12RelMod"]
    }
    ensure (r12DevBuild.exitCode == 0) s!"Expected coexisting default lakefile.toml build to succeed: {r12DevBuild.stderr}"
    -- The newly added default configuration must be visible without clearing the cache.
    Lean.searchPathRef.set ((r12RelPkg / ".dev-build" / "lib" / "lean") :: savedSearchPath)
    let r12DevResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r12RelSrc] `R12RelMod "src/R12RelMod.lean"
    ensure (r12DevResolved? == some expectedR12Rel)
      s!"Expected default lakefile.toml (.dev-build) to resolve alongside release.olean: expected {expectedR12Rel}, got {repr r12DevResolved?}"
    let r12LibPkg := producerTmp / "r12-libdir-pkg"
    let r12LibSrc := r12LibPkg / "src"
    let r12LibFile := r12LibSrc / "R12LibMod.lean"
    IO.FS.createDirAll r12LibSrc
    IO.FS.writeFile r12LibFile "def r12LibVal : Nat := 1\n"
    IO.FS.writeFile (r12LibPkg / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\npackage r12lib where\n  leanLibDir := \"lean-objects\"\n" ++
      "@[default_target]\nlean_lib R12LibMod where\n  srcDir := \"src\"\n"
    let r12LibBuild ← IO.Process.output {
      cmd := "lake", args := #["-d", r12LibPkg.toString, "build", "R12LibMod"]
    }
    ensure (r12LibBuild.exitCode == 0) s!"Expected custom leanLibDir build to succeed: {r12LibBuild.stderr}"
    Lean.searchPathRef.set ((r12LibPkg / ".lake" / "build" / "lean-objects") :: savedSearchPath)
    let r12LibResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r12LibSrc] `R12LibMod "src/R12LibMod.lean"
    let expectedR12Lib ← IO.FS.realPath r12LibFile
    ensure (r12LibResolved? == some expectedR12Lib)
      s!"Expected custom leanLibDir package to resolve src/R12LibMod.lean: expected {expectedR12Lib}, got {repr r12LibResolved?}"
    -- Cold active-toolchain lookup (`Init.Prelude`) must resolve via fast toolchain check
    -- without scanning workspace packages.
    Informal.RuntimeCache.clear
    Lean.searchPathRef.set savedSearchPath
    let t0 ← IO.monoMsNow
    let preludeResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFile? `Init.Prelude "Init/Prelude.lean"
    let elapsedMs := (← IO.monoMsNow) - t0
    ensure (preludeResolved?.isSome && elapsedMs < 2000)
      s!"Expected cold Init.Prelude toolchain lookup to resolve fast without workspace scan: resolved={repr preludeResolved?}, elapsedMs={elapsedMs}"
    let tWarm ← IO.monoMsNow
    for _ in [:100] do
      let _ ← Informal.SourceResolution.resolveOwnedModuleSourceFile? `Init.Prelude "Init/Prelude.lean"
    let warmElapsedMs := (← IO.monoMsNow) - tWarm
    ensure (warmElapsedMs < 500)
      s!"Expected 100 warm Init.Prelude lookups to reuse cached toolchain (<500ms), took {warmElapsedMs}ms"
    -- Unrelated ancestor `lakefile.lean` above child package must never be evaluated or
    -- have `.lake/` artifacts written into it, and cold `lakefile.lean` lookup must not
    -- mutate `Lean.searchPathRef` for concurrent tasks.
    let r8Parent := producerTmp / "r8-parent"
    let r8Child := r8Parent / "r8-child"
    let r8ChildBuildOleanDir := r8Parent / "r8-child-build" / "lib" / "lean"
    let r8ChildSrc := r8Child / "src"
    let r8ChildFile := r8ChildSrc / "R8ChildMod.lean"
    IO.FS.createDirAll r8ChildBuildOleanDir
    IO.FS.createDirAll r8ChildSrc
    IO.FS.writeFile (r8Parent / "lakefile.lean") "import Lake\n#error \"parent lakefile must not be evaluated\"\n"
    IO.FS.writeFile (r8Child / "lakefile.lean") <|
      "import Lake\nopen Lake DSL\n" ++
      "def childOut : System.FilePath := \"../r8-child-build\"\n" ++
      "package r8child where\n  buildDir := childOut\n"
    IO.FS.writeFile (r8ChildBuildOleanDir / "R8ChildMod.olean") ""
    IO.FS.writeFile r8ChildFile "-- r8 child module\n"
    let pinnedSearchPath := r8ChildBuildOleanDir :: savedSearchPath
    Lean.searchPathRef.set pinnedSearchPath
    let stopFlag ← IO.mkRef false
    let observedMutation ← IO.mkRef false
    let watcher ← IO.asTask do
      while !(← stopFlag.get) do
        let cur ← Lean.searchPathRef.get
        if cur != pinnedSearchPath then
          observedMutation.set true
        IO.sleep 1
    let r8ChildResolved? ← Informal.SourceResolution.resolveOwnedModuleSourceFileWith?
      [r8ChildSrc] `R8ChildMod "src/R8ChildMod.lean"
    stopFlag.set true
    let _ := watcher.get
    let expectedR8Child ← IO.FS.realPath r8ChildFile
    ensure (r8ChildResolved? == some expectedR8Child)
      s!"Expected child package to resolve cleanly: expected {expectedR8Child}, got {repr r8ChildResolved?}"
    ensure (!(← observedMutation.get))
      "Cold lakefile.lean lookup mutated Lean.searchPathRef while concurrent task was running"
    ensure (!(← (r8Parent / ".lake").pathExists) && !(← (r8Child / ".lake").pathExists))
      "Cold lakefile.lean lookup wrote .lake artifacts into parent or child package directory"
  finally
    Lean.searchPathRef.set savedSearchPath
    try IO.FS.removeDirAll producerTmp catch _ => pure ()

  -- Manifest path discovery (`html-single` fallback) and cache reuse / invalidation / deletion.
  let tmpDir : System.FilePath := "/tmp" / s!"vbp-widget-test-{← IO.monoNanosNow}"
  IO.FS.createDirAll tmpDir
  let multiManifest := tmpDir / "html-multi.json"
  let singleManifest := tmpDir / "html-single.json"
  try
    let file1 : PreviewManifest.File := { nodes := #[mkCatalogRow liveLabel "First"] }
    IO.FS.writeFile singleManifest (← IO.ofExcept file1.encode).compress
    let chosen1 ← Widget.resolveManifestPath #[multiManifest, singleManifest]
    ensure (chosen1 == singleManifest)
      s!"Expected fallback to existing html-single manifest; got {chosen1}"

    let (stamp1, res1) ← Widget.readDiskGraphCached singleManifest
    ensure (stamp1.isSome && res1.isOk) "Expected first cached disk graph read to succeed"
    let (stamp2, res2) ← Widget.readDiskGraphCached singleManifest
    ensure (stamp2 == stamp1 && res2.isOk) "Expected second cached disk graph read to hit cache"
    let file2 : PreviewManifest.File := {
      nodes := #[mkCatalogRow liveLabel "Second", mkCatalogRow diskOnlyLabel "Added"]
    }
    IO.FS.writeFile singleManifest (← IO.ofExcept file2.encode).compress
    let (stamp3, res3) ← Widget.readDiskGraphCached singleManifest
    match res3 with
    | .ok loaded =>
      let nodeCount := loaded.model.nodes.size
      ensure (stamp3 != stamp1 && nodeCount == 2)
        "Expected modified manifest to invalidate cache and reload"
    | .error err => throw (IO.userError s!"Expected reload after manifest update: {err}")
    IO.FS.removeFile singleManifest
    let (stamp4, res4) ← Widget.readDiskGraphCached singleManifest
    ensure (stamp4.isNone && !res4.isOk) "Expected deleted manifest to return error and clear cache"
    let chosen2 ← Widget.resolveManifestPath #[multiManifest, singleManifest]
    ensure (chosen2 == multiManifest)
      s!"Expected first candidate as default when none exist; got {chosen2}"

    -- Editor widget DOT uses transparent background so VS Code theme controls the canvas.
    let themeModel ← Widget.computeGraphModel {} {} none none (.ok (Widget.DiskGraphSnapshot.ofFile file1))
    let themePayload := Widget.projectGraphView themeModel { pos := { line := 0, character := 0 } }
    ensure (hasSubstr themePayload.dot "bgcolor=\"transparent\"")
      s!"Expected widget DOT to emit transparent bgcolor; got:\n{themePayload.dot}"
    let defaultDot := (mkDiskGraph #[mkNode liveLabel "First"]).toModel.toDotWith {}
    ensure (hasSubstr defaultDot "bgcolor=\"white\"")
      s!"Expected default web DOT to retain white bgcolor; got:\n{defaultDot}"

    -- Reusable `GraphModel.neighborhood` / `neighborhoodOf` / `induce` and k-hop view projection:
    -- Chain: root -> hub -> focus -> child -> grandchild, plus unrelated sibling: hub -> sibling.
    -- Directed cones avoid hub explosion: focusing on `focus` must NOT pull in `sibling` via `hub`.
    let nRoot := Name.mkSimple "khop.root"
    let nHub := Name.mkSimple "khop.hub"
    let nFocus := Name.mkSimple "khop.focus"
    let nChild := Name.mkSimple "khop.child"
    let nGrand := Name.mkSimple "khop.grandchild"
    let nSibling := Name.mkSimple "khop.sibling"
    let nIsolated := Name.mkSimple "khop.isolated"
    let gMain := Name.mkSimple "khop.group.main"
    let gSibling := Name.mkSimple "khop.group.sibling"
    let khopModel : Graph.GraphModel := {
      nodes := #[
        mkNode nRoot "Root",
        mkNode nHub "Hub" (statementUses := #[{ label := nRoot }]),
        mkNode nFocus "Focus" (parent? := some gMain) (statementUses := #[{ label := nHub }]),
        { mkNode nChild "Child" (parent? := some gMain) with proofUses := #[{ label := nFocus }] },
        mkNode nGrand "Grandchild" (statementUses := #[{ label := nChild }]),
        mkNode nSibling "Unrelated Sibling" (parent? := some gSibling) (statementUses := #[{ label := nHub }]),
        mkNode nIsolated "Disconnected Component"
      ]
      groupMetadata := #[
        { label := gMain, title := "Main Group", declared := true },
        { label := gSibling, title := "Sibling Group", declared := true }
      ]
    }
    let labelSet (m : Graph.GraphModel) : Array Name := m.nodes.map (·.label)
    let hasAll (arr : Array Name) (expected : Array Name) : Bool :=
      arr.size == expected.size && expected.all arr.contains

    let h0 := khopModel.neighborhood nFocus 0
    ensure (hasAll (labelSet h0) #[nFocus])
      s!"Expected 0-hop neighborhood to contain only focus; got {labelSet h0}"
    ensure (h0.groupMetadata.map (·.label) == #[gMain])
      s!"Expected induced groupMetadata to keep only referenced groups; got {h0.groupMetadata.map (·.label)}"

    let h1 := khopModel.neighborhood nFocus 1
    ensure (hasAll (labelSet h1) #[nHub, nFocus, nChild])
      s!"Expected 1-hop directed neighborhood [hub, focus, child]; got {labelSet h1}"

    let h2 := khopModel.neighborhood nFocus 2
    ensure (hasAll (labelSet h2) #[nRoot, nHub, nFocus, nChild, nGrand])
      s!"Expected 2-hop directed neighborhood to exclude unrelated hub sibling; got {labelSet h2}"

    let upOnly := khopModel.neighborhoodOf #[nFocus] 2 0
    ensure (hasAll (labelSet upOnly) #[nRoot, nHub, nFocus])
      s!"Expected upstream-only 2-hop cone [root, hub, focus]; got {labelSet upOnly}"

    let downOnly := khopModel.neighborhoodOf #[nFocus] 0 1
    ensure (hasAll (labelSet downOnly) #[nFocus, nChild])
      s!"Expected downstream-only 1-hop cone [focus, child]; got {labelSet downOnly}"

    let unknownSeed := khopModel.neighborhood (Name.mkSimple "khop.missing") 2
    ensure unknownSeed.nodes.isEmpty "Expected unknown focus seed to produce empty neighborhood"

    -- Verify `projectGraphView` slices both DOT and `locs` to the k-hop neighborhood,
    -- falls back to `fileNodes` when `focus := none`, distinguishes unbounded reachability
    -- from `fullGraph := true`, and returns all components when `fullGraph := true`.
    let dummyRange : Lsp.Range :=
      { start := { line := 0, character := 0 }, «end» := { line := 0, character := 1 } }
    let locMap : Lean.NameMap (Lsp.DocumentUri × Lsp.Range) :=
      khopModel.nodes.foldl (init := ({} : Lean.NameMap (Lsp.DocumentUri × Lsp.Range))) fun acc node =>
        acc.insert node.label (s!"file:///tmp/{node.label}.lean", dummyRange)
    let cachedKhop : Widget.CachedGraphModel := {
      model := khopModel.canonicalize
      nodeSet := khopModel.nodes.foldl (init := {}) fun acc n => acc.insert n.label
      locations := locMap
      fileNodes := #[nFocus]
    }
    let zeroPos : Lsp.Position := { line := 0, character := 0 }
    let v1 := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, upstreamHops := some 1, downstreamHops := some 1
    }
    ensure (v1.panel.totalNodes == 7 && v1.panel.shownNodes == 3 && v1.locs.size == 3 && v1.panel.focus == some "khop.focus")
      s!"Expected 1-hop view to slice locs & nodes to 3/7; got shown={v1.panel.shownNodes}, total={v1.panel.totalNodes}, locs={v1.locs.size}"
    ensure (!hasSubstr v1.dot "khop.sibling" && !hasSubstr v1.dot "khop.isolated")
      "Expected 1-hop DOT to exclude nodes outside the neighborhood"

    let vUp := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, upstreamHops := some 2, downstreamHops := some 0
    }
    ensure (vUp.panel.shownNodes == 3 && vUp.locs.size == 3 &&
        hasSubstr vUp.dot "khop.root" && !hasSubstr vUp.dot "khop.child")
      s!"Expected upstream-only 2-hop view to contain root/hub/focus only; got shown={vUp.panel.shownNodes}"

    let vDown := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, upstreamHops := some 0, downstreamHops := some 1
    }
    ensure (vDown.panel.shownNodes == 2 && vDown.locs.size == 2 &&
        hasSubstr vDown.dot "khop.child" && !hasSubstr vDown.dot "khop.hub")
      s!"Expected downstream-only 1-hop view to contain focus/child only; got shown={vDown.panel.shownNodes}"

    let vUnboundedReach := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, fullGraph := false, upstreamHops := none, downstreamHops := none
    }
    ensure (vUnboundedReach.panel.totalNodes == 7 && vUnboundedReach.panel.shownNodes == 5 &&
        !hasSubstr vUnboundedReach.dot "khop.isolated" && !hasSubstr vUnboundedReach.dot "khop.sibling")
      s!"Expected unbounded directed reachability (fullGraph=false) to exclude disconnected and sibling nodes (5/7); got shown={vUnboundedReach.panel.shownNodes}"

    let vFileFallback := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := none, upstreamHops := some 1, downstreamHops := some 1
    }
    ensure (vFileFallback.panel.shownNodes == 3 && vFileFallback.panel.focus.isNone)
      s!"Expected focus=none with fileNodes=[focus] to seed 1-hop neighborhood (3 nodes); got {vFileFallback.panel.shownNodes}"

    let quoted := `«sec:1».«thm:2»
    let quotedView := Widget.projectGraphView {
      model := { nodes := #[mkNode quoted "Quoted"] }
      nodeSet := ({} : NameSet).insert quoted
    } { pos := zeroPos, focus := some quoted }
    ensure (quotedView.panel.focus == some "«sec:1».«thm:2»")
      "The focus must use public label formatting without stripping part of a qualified name"
    let linked := { quotedView with locs := #[(Name.mkSimple "thm:2", "file:///Doc.lean", ⟨zeroPos, zeroPos⟩)] }
    let wire := linked.toRpcJson
    let some loc := (wire.getObjValAs? (Array Json) "locs").toOption.bind (·[0]?)
      | throw <| IO.userError "Missing graph source location"
    ensure ((loc.getObjValAs? String "label").toOption == some "thm:2" &&
        (loc.getObjValAs? String "key").toOption == some "«thm:2»")
      "Keep the public preview label distinct from the DOT key"
    ensure (Widget.graphCountText 0 0 == "" && Widget.graphCountText 3 10 == "3 / 10 nodes" &&
        Widget.graphCountText 7 7 == "7 nodes") "Unexpected graph counts"

    let removed := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some `removed, upstreamHops := some 1, downstreamHops := some 1
    }
    ensure (removed.panel.focus.isNone && removed.dot == vFileFallback.dot)
      "A removed label must fall back to file seeds without advertising the old focus"
    let vAll := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, fullGraph := true, upstreamHops := none, downstreamHops := none
    }
    ensure (vAll.panel.focus.isNone && vAll.panel.totalNodes == 7 && vAll.panel.shownNodes == 7 && vAll.locs.size == 7 &&
        hasSubstr vAll.dot "khop.isolated")
      s!"Expected fullGraph=true view to include all 7 nodes (including disconnected component); got shown={vAll.panel.shownNodes}, locs={vAll.locs.size}"

    -- Verify `buildModel` uses readable `Label.publicString` for colon labels while
    -- `toDotWith` preserves explicit authored display labels verbatim and honors `bgcolor`.
    let colonLabel := Name.mkSimple "thm:Cohn-Elkies-periodic"
    let .ok emptyRegistry := Translations.admit {}
      | throw <| IO.userError "Failed to compile empty registry"
    let fallbackModel := Graph.buildModel (.ofRegistry emptyRegistry) #[colonLabel]
    let some fallbackNode := fallbackModel.nodes.find? (·.label == colonLabel)
      | throw <| IO.userError "Expected buildModel to retain root colon label"
    ensure (fallbackNode.displayLabel == "thm:Cohn-Elkies-periodic")
      s!"Expected buildModel displayLabel to strip guillemets; got {repr fallbackNode.displayLabel}"
    let explicitNode : Graph.NodeData := {
      fallbackNode with displayLabel := "  «thm:Cohn-Elkies-periodic»  "
    }
    let explicitDot := ({ nodes := #[explicitNode] } : Graph.GraphModel).toDotWith
      { direction := .TB } (bgcolor := "transparent") (includeLinks := false)
    ensure (hasSubstr explicitDot "bgcolor=\"transparent\";" &&
        hasSubstr explicitDot "label=\"  «thm:Cohn-Elkies-periodic»  \"")
      s!"Expected explicit displayLabel and transparent bgcolor in DOT; got:\n{explicitDot}"

    -- Verify undeclared group titles use readable `Label.publicString` in both `toDotWith` and `finish`.
    let undeclaredGroup := Name.mkSimple "grp:examples"
    let gChildA := Name.mkSimple "thm:groupA"
    let gChildB := Name.mkSimple "thm:groupB"
    let undeclaredGroupModel : Graph.GraphModel := {
      nodes := #[
        mkNode gChildA "Group A" (parent? := some undeclaredGroup),
        mkNode gChildB "Group B" (parent? := some undeclaredGroup)
      ]
    }
    let undeclaredDot := undeclaredGroupModel.toDotWith { direction := .TB } (includeLinks := false)
    ensure (hasSubstr undeclaredDot "label=\"grp:examples\"" && !hasSubstr undeclaredDot "label=\"«grp:examples»\"")
      s!"Expected undeclared group cluster label to strip guillemets in toDotWith; got:\n{undeclaredDot}"
    let undeclaredFinished := undeclaredGroupModel.finish "undeclared-group" {}
    ensure (undeclaredFinished.groups.any fun g => g.label == undeclaredGroup && g.title == "grp:examples")
      s!"Expected undeclared group metadata title to strip guillemets in finish; got {repr (undeclaredFinished.groups.map (·.title))}"

    -- Verify DOT node identifiers escape embedded quotes, preserve ordinary backslashes,
    -- and handle backslash-before-quote combinations without producing invalid DOT.
    let quoteLabel := Name.mkSimple "thm:\"A\""
    let slashLabel := Name.mkSimple "thm:a\\b"
    let slashQuoteLabel := Name.mkSimple "thm:a\\\"b"
    let doubleSlashQuoteLabel := Name.mkSimple "thm:a\\\\\"b"
    let targetLabel := Name.mkSimple "thm:B"
    let quoteModel : Graph.GraphModel := {
      nodes := #[
        mkNode quoteLabel "thm:\"A\"",
        mkNode slashLabel "thm:a\\b",
        mkNode slashQuoteLabel "thm:a\\\"b",
        mkNode doubleSlashQuoteLabel "thm:a\\\\\"b",
        mkNode targetLabel "thm:B"
          (statementUses := #[
            { label := quoteLabel }, { label := slashLabel },
            { label := slashQuoteLabel }, { label := doubleSlashQuoteLabel }
          ])
      ]
    }
    let quoteDot := quoteModel.toDotWith { direction := .TB } (includeLinks := false)
    let escapedQuoteId := "\"«thm:\\\"A\\\"»\""
    let slashId := "\"«thm:a\\b»\""
    let slashQuoteId := "\"«thm:a\\\\\\\"b»\""
    let doubleSlashQuoteId := "\"«thm:a\\\\\\\\\\\"b»\""
    ensure (hasSubstr quoteDot s!"{escapedQuoteId} [" &&
        hasSubstr quoteDot s!"{escapedQuoteId} -> \"«thm:B»\"" &&
        hasSubstr quoteDot s!"{slashId} [" &&
        hasSubstr quoteDot s!"{slashId} -> \"«thm:B»\"" &&
        hasSubstr quoteDot s!"{slashQuoteId} [" &&
        hasSubstr quoteDot s!"{slashQuoteId} -> \"«thm:B»\"" &&
        hasSubstr quoteDot s!"{doubleSlashQuoteId} [" &&
        hasSubstr quoteDot s!"{doubleSlashQuoteId} -> \"«thm:B»\"")
      s!"Expected DOT node IDs to quote quotes/backslashes validly; got:\n{quoteDot}"

    -- Verify `verso.blueprint.widget` option defaults to true and respects opt-out.
    ensure (Widget.widgetEnabled {}) "Expected verso.blueprint.widget to default to true"
    ensure (!Widget.widgetEnabled (Widget.verso.blueprint.widget.set {} false))
      "Expected verso.blueprint.widget := false to disable the widget"
  finally
    try IO.FS.removeFile multiManifest catch _ => pure ()
    try IO.FS.removeFile singleManifest catch _ => pure ()
    try IO.FS.removeDir tmpDir catch _ => pure ()

-- Verify `effectiveOptionsAt` prefers the deepest `InfoTree` elaboration context covering
-- the cursor (for scoped `set_option verso.blueprint.widget false in`) and falls back to
-- `cmdState.scopes` when no info node covers the cursor.
#eval show CommandElabM Unit from do
  let cmdState ← get
  let synthMap := FileMap.ofString (String.ofList (List.replicate 120 'a'))
  let mkOriginalStx (start stop : Nat) (tok : String) : Syntax :=
    Syntax.atom (.original "".toRawSubstring ⟨start⟩ "".toRawSubstring ⟨stop⟩) tok
  let wrapOpts (opts : Options) (tree : InfoTree) : InfoTree :=
    .context (.commandCtx {
      env := cmdState.env
      fileMap := synthMap
      mctx := {}
      currNamespace := .anonymous
      openDecls := []
      options := opts
      ngen := {}
    }) tree
  let disabledOpts := Widget.verso.blueprint.widget.set {} false
  let outerStx := mkOriginalStx 0 100 "outer"
  let innerStx := mkOriginalStx 20 40 "inner"
  let scopedTree := wrapOpts {} <| InfoTree.node
    (.ofCommandInfo { elaborator := `test.outer, stx := outerStx })
    (#[wrapOpts disabledOpts <| InfoTree.node
      (.ofCommandInfo { elaborator := `test.inner, stx := innerStx })
      PersistentArray.empty].toPArray')
  let insidePos := synthMap.utf8PosToLspPos ⟨25⟩
  let outsidePos := synthMap.utf8PosToLspPos ⟨5⟩
  let uncoveredPos := synthMap.utf8PosToLspPos ⟨110⟩
  unless !Widget.widgetEnabled (Widget.effectiveOptionsAt scopedTree cmdState synthMap insidePos) do
    throwError "Expected `effectiveOptionsAt` to resolve `verso.blueprint.widget := false` inside scoped InfoTree node"
  unless Widget.widgetEnabled (Widget.effectiveOptionsAt scopedTree cmdState synthMap outsidePos) do
    throwError "Expected `effectiveOptionsAt` to resolve outer enabled option outside scoped inner node"
  let disabledCmdState : Command.State := {
    cmdState with
    scopes := cmdState.scopes.map fun sc => { sc with opts := Widget.verso.blueprint.widget.set sc.opts false }
  }
  unless !Widget.widgetEnabled (Widget.effectiveOptionsAt scopedTree disabledCmdState synthMap uncoveredPos) do
    throwError "Expected `effectiveOptionsAt` to fall back to `cmdState.scopes` when no InfoTree node covers cursor"
  -- End-to-end `collectNodeLocations` from a separate consumer working directory must
  -- decode `SourceData.modulePath` (`Vir.nameKey`) via typed module names and resolve
  -- `widget.test.formal` and `widget.test.informal` to the exact producer URI.
  let envState := Environment.informalExt.getState cmdState.env
  let formalLabel := Name.mkSimple "widget.test.formal"
  let informalLabel := Name.mkSimple "widget.test.informal"
  let origCwd ← IO.currentDir
  let savedSearchPath ← Lean.searchPathRef.get
  IO.FS.withTempDir fun tmpDir => do
    let producerPkg := tmpDir / "producer-pkg"
    let producerOleanDir := producerPkg / ".lake" / "build" / "lib" / "lean"
    let producerFile := producerPkg / "tests" / "VersoBlueprintTests" / "BlueprintWidget.lean"
    let consumerCwd := tmpDir / "consumer-cwd"
    IO.FS.createDirAll (producerOleanDir / "VersoBlueprintTests")
    IO.FS.createDirAll (producerFile.parent.getD producerPkg)
    IO.FS.createDirAll consumerCwd
    IO.FS.writeFile (producerOleanDir / "VersoBlueprintTests" / "BlueprintWidget.olean") ""
    IO.FS.writeFile producerFile "-- producer BlueprintWidget copy\n"
    let expectedProducerUri := System.Uri.pathToUri (← IO.FS.realPath producerFile)
    try
      Lean.searchPathRef.set (producerOleanDir :: savedSearchPath)
      IO.Process.setCurrentDir consumerCwd
      let fromConsumerLocs ← Widget.collectNodeLocations envState none #[
        mkNode formalLabel "Formal",
        mkNode informalLabel "Informal"
      ]
      let consumerUriOf (label : Name) : Option Lsp.DocumentUri :=
        (fromConsumerLocs.find? (·.1 == label)).map (·.2.1)
      unless consumerUriOf formalLabel == some expectedProducerUri &&
          consumerUriOf informalLabel == some expectedProducerUri do
        throwError s!"Expected collectNodeLocations from separate cwd to resolve producer URI {expectedProducerUri}: formal={repr (consumerUriOf formalLabel)}, informal={repr (consumerUriOf informalLabel)}"
    finally
      IO.Process.setCurrentDir origCwd
      Lean.searchPathRef.set savedSearchPath
  pure ()

-- Check that the manifest and the program served by the editor describe the same resources.
#eval show IO Unit from do
  let manifest ← match Widget.embeddedVirWidgetManifest () with
    | .ok m => pure m
    | .error err => throw (IO.userError s!"embeddedVirWidgetManifest failed: {err}")
  ensure (manifest.runtimeContentId.length == 64 && manifest.programContentId.length == 64)
    s!"Expected 64-char SHA-256 contentIds, got runtime={manifest.runtimeContentId} program={manifest.programContentId}"

  let bundle ← match Widget.buildEmbeddedVirWidgetBundle () with
    | .ok b => pure b
    | .error err => throw (IO.userError s!"buildEmbeddedVirWidgetBundle failed: {err}")
  ensure (bundle.runtimeContentId == manifest.runtimeContentId &&
      bundle.programContentId == manifest.programContentId)
    "Expected VirWidgetBundle contentIds to match VirWidgetManifest"
  ensure (!bundle.wasmBase64.isEmpty && !bundle.irPackagesBase64.isEmpty)
    "Expected non-empty embedded WASM and IR package payloads"
  ensure (bundle.runtimeDescriptor.getObj?.isOk)
    "Expected a structured runtime descriptor"

/-! ## Project projection: producer vs reader

One project catalog is rendered with zero, one and two `{blueprint_graph}` blocks.
The finalized project graph is the producer. `File.toGraphModel` and the widget's
disk snapshot are the readers. Readers must give the same project whatever the
block count, and that project must match the producer node by node. -/

@[blueprint "widget.project.offsite"]
private theorem projectOffsite : True := trivial

private theorem projectCodeStmt : True := trivial

def projectBaseVal : Nat := 1
def projectImplVal : Nat := projectBaseVal + 1

#docs (Manual) projectCatalogDoc "Project catalog" :=
:::::::
:::group "widget.project.group"
Project Group
:::

:::definition "widget.project.base" (parent := "widget.project.group") (lean := "projectBaseVal")
Base definition.
:::

:::definition "widget.project.impl" (lean := "projectImplVal") (autoDeps := true)
Its Lean implementation uses the base, which is a proof-axis dependency.
:::

:::theorem "widget.project.thm" (parent := "widget.project.group") (uses := "widget.project.base, widget.project.thm, widget.project.offsite, widget.project.ghost")
Theorem citing a rendered node, itself, a captured off-site node and an unknown label.
:::

:::proof "widget.project.thm" (uses := "widget.project.code_stmt")
Proof citing the code-only theorem.
:::

:::theorem "widget.project.code_stmt" (lean := "projectCodeStmt")
:::

:::proof "widget.project.code_stmt"
Prose proof: the default preview falls back to the proof facet.
:::

:::theorem "widget.project.code_only" (lean := "Nat.add_comm")
:::
:::::::

#docs (Manual) projectGraphA "Graph A" :=
:::::::
{blueprint_graph}
:::::::

#docs (Manual) projectGraphB "Graph B" :=
:::::::
{blueprint_graph (direction := LR)}
:::::::

-- The shared edge rule used by the live graph and the manifest reader.
#eval show IO Unit from do
  let use (role target : Name) : Realizations.AuthoredUse :=
    { source := ⟨`a, `verso, `prose, role⟩, target := .bare target .complete, intent := .technical }
  let axis (u : Realizations.AuthoredUse) := u.graphRef?.map (·.1)
  ensure (axis (use `statement `b) == some `statement && axis (use `proof `b) == some `proof &&
      axis (use `implementation `b) == some `proof && axis (use `custom `b) == some `custom)
    "graphRef? must use the source axis, with implementation as proof"
  ensure ((use `statement `a).graphRef?.isNone && (use `implementation `a).graphRef?.isNone)
    "graphRef? must drop self references"
  ensure ((use `proof `b).graphRef?.map (·.2) == some { label := `b, intent := .technical })
    "graphRef? must keep the authored target's reference"

-- The manifest reader applies the same rule to persisted uses. Hidden uses are dropped,
-- and only a `missing-node` target becomes a placeholder; an off-site reference is kept as is.
#eval show IO Unit from do
  let (thm, defn, missing, offsite, hidden) :=
    (`edge.thm, `edge.def, `edge.missing, `edge.offsite, `edge.hidden)
  let file : PreviewManifest.File := {
    nodes := #[mkCatalogRow thm "Theorem", mkCatalogRow defn "Definition"]
    frontier := fixtureSnapshot { uses := #[
      fixtureUseEdge thm `statement defn,
      fixtureUseEdge thm `statement thm,
      fixtureUseEdge thm `proof missing (missingNode := true),
      fixtureUseEdge thm `proof offsite,
      fixtureUseEdge defn `implementation thm,
      fixtureUseEdge thm `statement hidden (defaultVisible := false) (missingNode := true)] } }
  let model := file.toGraphModel
  let uses (label : Name) (axis : Graph.NodeData → Array Data.UseRef) :=
    ((model.nodes.find? (·.label == label)).map fun n => (axis n).map (·.label)).getD #[]
  ensure (uses thm (·.statementUses) == #[defn] && uses thm (·.proofUses) == #[missing, offsite])
    s!"Unexpected theorem uses: {repr (model.nodes.find? (·.label == thm))}"
  ensure (uses defn (·.statementUses) == #[] && uses defn (·.proofUses) == #[thm])
    "An implementation use must be a proof-axis use"
  ensure (model.nodes.size == 3 && #[defn, thm, missing].all (model.nodes.map (·.label)).contains &&
      (model.nodes.find? (·.label == missing)).any (·.warnings.unknownRef))
    s!"Only the missing target may become a placeholder; got {model.nodes.map (·.label)}"

-- Use metadata belongs to its facet. Proof order can disagree with statement
-- order, and manual priority is independent of arrival order on each axis.
#eval show IO Unit from do
  let src := `caller
  let auto (role target : Name) :=
    { fixtureUseEdge src role target with origin := .automatic, intent := .auxiliary }
  let manual (role target : Name) :=
    { fixtureUseEdge src role target with intent := .technical }
  let file : PreviewManifest.File := {
    nodes := #[mkCatalogRow src "Caller", mkCatalogRow `b "B", mkCatalogRow `a "A"]
    frontier := fixtureSnapshot { uses := #[
      auto `proof `a, auto `statement `b, manual `statement `a, manual `statement `b,
      auto `statement `a, manual `implementation `c, fixtureUseEdge src `statement src,
      fixtureUseEdge `outside `proof `skipped (missingNode := true)] } }
  let (rows, missing) := file.mapNodeDependencies fun row _ deps => (row.label, deps)
  let stmt : Relation.Dependency := { facet := .statement, intent := .technical }
  let automatic : Relation.Dependency := { facet := .proof, origin := .automatic, intent := .auxiliary }
  ensure (missing.isEmpty && rows == #[
      (src, #[(`b, #[stmt]), (`a, #[stmt, automatic]), (`c, #[{ facet := .proof, intent := .technical }])]),
      (`b, #[]), (`a, #[])])
    "Visible targets lost their order, axis, origin or intent"
  let graph := file.toGraphModel.finish "shared" {}
  ensure (graph.edges == #[
      { source := `b, target := src, axes := #[.statement] },
      { source := `a, target := src, axes := #[.statement, .proof] }])
    "Only the graph drops the off-site reference"

private partial def partBlocks (part : Doc.Part Genre.Manual) : Array (Doc.Block Genre.Manual) :=
  part.content ++ part.subParts.foldl (init := #[]) fun acc child => acc ++ partBlocks child

private def projectFiles (model : Informal.RenderModel)
    (graphs : Array (Doc.VersoDoc Genre.Manual))
    (selections : Array (Array Name) := #[]) : IO PreviewManifest.Files := do
  let impls := model.withExtensions extension_impls%
  let blocks := graphs.foldl (init := partBlocks projectCatalogDoc.toPart) fun acc doc =>
    acc ++ partBlocks doc.toPart
  let blocks := blocks ++ selections.map fun labels =>
    .other (Informal.Commands.Block.graph { selection := some labels }) #[]
  let (_, state) ← Informal.traverseManualBlocks blocks impls (fun msg => throw <| IO.userError msg)
  let prepared := PreviewManifest.PreparedPreviewState.prepare state
  let files ← PreviewManifest.buildPreviewDataFiles none impls (fun msg => throw <| IO.userError msg) prepared
  -- Check against live traversal, which has its own panel order and can see
  -- captured targets outside the site. Include each facet of the same target.
  let index := files.manifest.index
  for row in files.manifest.nodes do
    let .ok data := RenderingResolution.canonical prepared.state row.label
      | throw <| IO.userError s!"Missing live occurrence for {row.label}"
    let panels := index.panels row.label
    let saved (rows : Array PreviewManifest.RelatedEntry) :=
      rows.map fun r => (r.label, r.title, r.href, r.dependencies)
    let live (rows : Array RelatedPanel.PanelEntry) :=
      rows.map fun r => (r.label, r.previewTitle, r.href, r.dependencies)
    ensure (saved panels.uses == live (RelatedPanel.usesEntries prepared.state data none) &&
      saved panels.usedBy == live (RelatedPanel.usedByEntries prepared.state data))
      s!"Saved panel destinations or dependencies differ from live traversal for {row.label}"
    if let some entry := index.primaryEntry? row then
      let group := fun (g : PreviewManifest.GroupRelation) => (g.toGroupMetadata, saved g.entries)
      let liveGroup := PreviewManifest.groupRelationForEntry? prepared.state entry
      ensure (entry.parent == data.parent && panels.group?.map group == liveGroup.map group)
        s!"Saved group differs from live traversal for {row.label}"
  return files

/-- Keys of two JSON objects whose values differ. -/
private def differingFields (a b : Json) : Array String :=
  let fields (j : Json) : Array String := match j with
    | .obj kvs => kvs.toArray.map (·.1)
    | _ => #[]
  let keys := (fields a ++ fields b).foldl (init := #[]) fun acc k => if acc.contains k then acc else acc.push k
  keys.filter fun k => (a.getObjVal? k).toOption != (b.getObjVal? k).toOption

private def sortedLabels (labels : Array Name) : Array Name :=
  labels.qsort (·.toString < ·.toString)

private def sortedEdges (edges : Array Graph.EdgeData) : Array (String × String × String) :=
  (edges.map fun e => (e.source.toString, e.target.toString, toString (toJson e.axes))).qsort
    fun a b => a.1 < b.1 || (a.1 == b.1 && (a.2.1 < b.2.1 || (a.2.1 == b.2.1 && a.2.2 < b.2.2)))

deriving instance BEq for PreviewManifest.RelatedEntry, PreviewManifest.GroupRelation, PreviewManifest.Panels

private def samePanels (generated copied : PreviewManifest.File) : Bool :=
  let original := generated.index
  let saved := copied.index
  copied.nodes.all fun node => saved.panels node.label == original.panels node.label

-- A group and two consumers share one stored destination, including after a copied-site read.
private def checkSharedDestination (file : PreviewManifest.File) (encoded : String) : IO Unit := do
  let base := Name.mkSimple "widget.project.base"
  let index := file.index
  let some entry := file.findPrimaryQueryableEntry? base.toString
    | throw <| IO.userError "Missing shared destination"
  let panels := index.panels base
  ensure (panels.usedBy.size == 2 && panels.group?.any (fun g => g.entries.any (·.label == base)))
    "Fixture must use the same destination in two panels and a group"
  ensure (countSubstr encoded ("\"title\":" ++ (toJson entry.title).compress) == 1)
    "A reference copied the destination title"
  for source in panels.usedBy do
    ensure ((index.panels source.label).uses.any (fun dep => dep.label == base && dep.title == entry.title))
      "A reference did not resolve the current destination title"

-- Failures are collected, so one run reports every divergence.
#eval withCapturedModel fun model => do
  let failures ← IO.mkRef (#[] : Array String)
  let check (ok : Bool) (msg : String) : IO Unit := unless ok do failures.modify (·.push msg)
  let offsite := Name.mkSimple "widget.project.offsite"
  let ghost := Name.mkSimple "widget.project.ghost"
  let thm := Name.mkSimple "widget.project.thm"
  let codeStmt := Name.mkSimple "widget.project.code_stmt"
  let impl := Name.mkSimple "widget.project.impl"
  let base := Name.mkSimple "widget.project.base"
  let tmpDir ← IO.FS.createTempDir
  try
    let generated ← projectFiles model #[]
    let sites := #[generated] ++ (← #[#[projectGraphA], #[projectGraphA, projectGraphB]].mapM (projectFiles model))
    -- Generation only advertises usable defaults, including a code-only node without prose,
    -- so the reader can trust `defaultPreview` without re-checking the cache.
    let index := PreviewManifest.PreviewArtifactIndex.ofFiles generated
    for entry in generated.manifest.previews.filter (·.defaultPreview) do
      check (index.resolves entry.key) s!"generated default preview {entry.key} does not resolve"
    check (generated.manifest.previews.any fun e =>
        e.label == Name.mkSimple "widget.project.code_only" && e.codeOnlyPreview && e.defaultPreview)
      "fixture: the code-only node must have a code-only default preview"
    let modelJson (m : Graph.GraphModel) := (toJson m).compress
    let reader0 := modelJson generated.manifest.toGraphModel
    for h : k in [0:sites.size] do
      let manifest := sites[k].manifest
      let graphs := sites[k].graphs
      check (graphs.size == k)
        s!"[{k} blocks] expected {k} prepared graphs, got {graphs.size}"
      -- The project catalog does not depend on graph blocks.
      check (manifest.nodes.map (·.label) == generated.manifest.nodes.map (·.label))
        s!"[{k} blocks] node catalog differs from the 0-block catalog"
      check (modelJson manifest.toGraphModel == reader0)
        s!"[{k} blocks] File.toGraphModel differs from the 0-block project"
      let snapshot := Widget.DiskGraphSnapshot.ofFile manifest
      check (modelJson snapshot.model == reader0)
        s!"[{k} blocks] widget disk snapshot differs from the 0-block project"
      let path := tmpDir / s!"manifest-{k}.json"
      let json ← IO.ofExcept manifest.encode
      check (!(json.getObjVal? "graphs").isOk) s!"[{k} blocks] manifest duplicated a graph"
      let encoded := json.compress
      IO.FS.writeFile path encoded
      let file ← PreviewManifest.readFile path
      checkSharedDestination file encoded
      check (modelJson file.toGraphModel == reader0)
        s!"[{k} blocks] copied manifest differs from the in-memory project"
      check (modelJson (Widget.DiskGraphSnapshot.ofFile file).model == reader0)
        s!"[{k} blocks] widget disk snapshot differs from the in-memory project"
      check (samePanels manifest file)
        s!"[{k} blocks] copied panel destinations or dependencies differ"
      -- Producer vs reader, for every prepared project graph.
      let projected := manifest.toGraphModel
      for graph in graphs do
        let tag := s!"[{k} blocks, {graph.key}]"
        check (sortedLabels (projected.nodes.map (·.label)) == sortedLabels (graph.nodes.map (·.label)))
          s!"{tag} node set: reader={sortedLabels (projected.nodes.map (·.label))} producer={sortedLabels (graph.nodes.map (·.label))}"
        for node in graph.nodes do
          match projected.nodes.find? (·.label == node.label) with
          | none => pure ()
          | some reader =>
            let diff := differingFields (toJson reader) (toJson node)
            check diff.isEmpty
              s!"{tag} {node.label} differs in {diff}: reader={(toJson reader).compress} producer={(toJson node).compress}"
        let readerGraph := projected.finish graph.key {}
        check (sortedEdges readerGraph.edges == sortedEdges graph.edges)
          s!"{tag} edges and axes: reader={sortedEdges readerGraph.edges} producer={sortedEdges graph.edges}"
        let groups (gs : Array Graph.GroupData) := (gs.map fun g => (g.label.toString, g.title, g.declared, sortedLabels g.children)).qsort (·.1 < ·.1)
        check (groups readerGraph.groups == groups graph.groups)
          s!"{tag} groups: reader={repr (groups readerGraph.groups)} producer={repr (groups graph.groups)}"
      -- Off-site vs unknown, self exclusion, default preview fallback and source navigation.
      let labels := projected.nodes.map (·.label)
      check (!labels.contains offsite)
        s!"[{k} blocks] captured off-site node must not become a project node or an unknown placeholder"
      check ((projected.nodes.find? (·.label == ghost)).any (·.warnings.unknownRef))
        s!"[{k} blocks] unknown label must be an unknownRef placeholder"
      check ((projected.nodes.find? (·.label == thm)).all fun n => !(n.statementUses.map (·.label)).contains thm)
        s!"[{k} blocks] self citation must not become an edge"
      check ((projected.nodes.find? (·.label == thm)).any fun n => (n.statementUses.map (·.label)).contains offsite)
        s!"[{k} blocks] the reference to a captured off-site node must be kept"
      check ((projected.nodes.find? (·.label == impl)).any fun n => n.proofUses.map (·.label) == #[base])
        s!"[{k} blocks] an implementation dependency must be a proof-axis use"
      for graph in graphs do
        check ((graph.nodes.find? (·.label == impl)).any fun n => n.proofUses.map (·.label) == #[base])
          s!"[{k} blocks, {graph.key}] fixture: the producer must record the implementation dependency"
      let some codeNode := projected.nodes.find? (·.label == codeStmt)
        | check false s!"[{k} blocks] missing {codeStmt}"
      check (codeNode.previewKey == PreviewKey.ofString? (PreviewCache.proofKey codeStmt))
        s!"[{k} blocks] code-only statement with a prose proof must preview the proof; got {repr codeNode.previewKey}"
      let proofLoc := (manifest.previews.find? (·.key == PreviewCache.proofKey codeStmt)).bind
        (·.sourceLocation.location)
      check (proofLoc.isSome && Widget.diskSourceLocation? snapshot codeNode == proofLoc)
        s!"[{k} blocks] click navigation for {codeStmt} must open the default (proof) preview location"
  finally
    IO.FS.removeDirAll tmpDir
  let failures ← failures.get
  unless failures.isEmpty do
    throw <| IO.userError (s!"{failures.size} projection divergences:\n" ++ "\n".intercalate failures.toList)

/-! ## Graph selections

A graph block selects project labels; it cannot add nodes or change dependencies.
`none` shows the whole project, `some #[]` an empty graph. -/

#eval withCapturedModel fun model => do
  let label := Name.mkSimple
  let (base, thm, ghost) := (label "widget.project.base", label "widget.project.thm", label "widget.project.ghost")
  let plain := (← projectFiles model #[]).manifest
  let site ← projectFiles model #[projectGraphA] #[#[base, thm], #[], #[thm, ghost]]
  let selected := site.manifest
  let json {α} [ToJson α] (a : α) := (toJson a).compress
  -- The catalog and the widget's project do not depend on selections.
  ensure (json selected.nodes == json plain.nodes && json selected.groups == json plain.groups)
    "Graph selections changed the node or group catalog"
  ensure (json selected.toGraphModel == json plain.toGraphModel &&
      json (Widget.DiskGraphSnapshot.ofFile selected).model == json plain.toGraphModel)
    "Graph selections changed the project read by the widget"
  ensure (site.graphs.size == 4) s!"Expected four graph occurrences, got {site.graphs.size}"
  let labelsOf (graph : Graph.GraphData) := graph.nodes.map (·.label)
  let some full := site.graphs.find? (labelsOf · |>.contains (label "widget.project.code_stmt"))
    | throw <| IO.userError "Missing the whole-project graph"
  let find (labels : Array Name) := site.graphs.find? fun g =>
    (labelsOf g).qsort (·.toString < ·.toString) == labels.qsort (·.toString < ·.toString)
  let some subset := find #[base, thm] | throw <| IO.userError "Missing the base/thm selection"
  let some empty := find #[] | throw <| IO.userError "Missing the explicitly empty selection"
  let some withGhost := find #[thm, ghost] | throw <| IO.userError "Missing the thm/ghost selection"
  -- A selection keeps project node data and induces edges and groups.
  for graph in #[subset, withGhost] do
    for node in graph.nodes do
      ensure ((full.nodes.find? (·.label == node.label)).any (json · == json node))
        s!"Selection changed node data for {node.label}"
  ensure (subset.edges.map (fun e => (e.source, e.target)) == #[(base, thm)] &&
      subset.groups.map (·.label) == #[label "widget.project.group"])
    s!"Unexpected induced edges or groups: {repr subset.edges} {repr subset.groups}"
  ensure (empty.edges.isEmpty && empty.groups.isEmpty) "An empty selection must stay empty"
  ensure ((withGhost.nodes.find? (·.label == ghost)).any (·.warnings.unknownRef))
    "Selecting an unknown project reference keeps its placeholder"
  -- A label the project graph does not show is an error, not a silently smaller graph:
  -- an unknown label, or a captured node without a rendered occurrence.
  for missing in #[label "widget.project.nope", label "widget.project.offsite"] do
    let failure ← try
        discard <| projectFiles model #[] #[#[thm, missing]]
        pure none
      catch err => pure (some err.toString)
    ensure (failure.any fun msg => msg.contains "project graph does not show" && msg.contains missing.toString)
      s!"Expected a selection error for {missing}, got {failure}"

/-! ## Statement-target fallback hardening (#631)

`Widget.moduleFromSourceLocation?` uses `Lean.searchModuleNameOfFileName` and
`Widget.statementTarget?` rejects stale host-absolute paths, paths outside the
active `LEAN_SRC_PATH`, and `disk?` entries belonging to already-loaded modules. -/

-- A bare `@[blueprint]` declaration with no docstring and no live statement prose
-- exercises `statementTargetWith?`'s `disk?` fallback path.
@[blueprint "widget.target.bare_decl"]
theorem widgetTargetBareDecl : True := trivial

#eval show Lean.Elab.Term.TermElabM Unit from do
  let env ← getEnv
  let label := Name.mkSimple "widget.target.bare_decl"
  let stmtKey := PreviewCache.statementKey label
  let sampleRange : Lsp.Range := ⟨⟨4, 0⟩, ⟨6, 0⟩⟩
  let mkDisk (path : String) : Widget.DiskGraphSnapshot :=
    { locationsByKey := ({} : Std.HashMap String Informal.Data.SourceLocation).insert stmtKey
        { path, range := sampleRange } }
  IO.FS.withTempDir fun dir => do
    let srcRoot := dir / "src"
    let outsideRoot := dir / "outside"
    let modFile := srcRoot / "SiblingPkg" / "Chapter.lean"
    let readmeFile := srcRoot / "README.md"
    let texFile := srcRoot / "SiblingPkg" / "Chapter.tex"
    let outsideFile := outsideRoot / "Foreign.lean"
    let escapeLink := srcRoot / "SiblingPkg" / "Escape.lean"
    IO.FS.createDirAll (srcRoot / "SiblingPkg")
    IO.FS.createDirAll outsideRoot
    IO.FS.writeFile modFile "def chapter : Nat := 0\n"
    IO.FS.writeFile readmeFile "# readme\n"
    IO.FS.writeFile texFile "\\section{Chapter}\n"
    IO.FS.writeFile outsideFile "def foreign : Nat := 0\n"
    let lnOut ← IO.Process.output { cmd := "ln", args := #["-s", outsideFile.toString, escapeLink.toString] }
    ensure (lnOut.exitCode == 0) s!"Failed to create escaping symlink fixture: {lnOut.stderr}"
    let srcPath : Lean.SearchPath := [srcRoot]
    let relSrcPath : Lean.SearchPath := [System.FilePath.mk "src"]
    let resolveMod := Widget.moduleFromSourceLocationWith? srcPath dir
    let resolveModRelSrcPath := Widget.moduleFromSourceLocationWith? relSrcPath dir
    let resolveUri (loc : Informal.Data.SourceLocation) (_ : Option Name) : IO (Option Lsp.DocumentUri) := do
      let p : System.FilePath := loc.path
      let resolved := if p.isAbsolute then p else dir / p
      return some (System.Uri.pathToUri (← IO.FS.realPath resolved))

    -- 1. `moduleFromSourceLocationWith?` uses `Lean.searchModuleNameOfFileName`:
    -- accepts existing `.lean` relative & absolute files inside `srcPath` (including relative `srcPath`
    -- entries resolved against `cwd` rather than process `IO.currentDir`), and rejects stale, outside,
    -- non-`.lean`, escaping-symlink, empty, and directory paths.
    let relMod? ← resolveMod { path := "src/SiblingPkg/Chapter.lean", range := sampleRange }
    let relSrcRootMod? ← resolveModRelSrcPath { path := "src/SiblingPkg/Chapter.lean", range := sampleRange }
    let absMod? ← resolveMod { path := modFile.toString, range := sampleRange }
    let staleAbsMod? ← resolveMod { path := "/nonexistent-ci-host/repo/src/SiblingPkg/Chapter.lean", range := sampleRange }
    let outsideAbsMod? ← resolveMod { path := outsideFile.toString, range := sampleRange }
    let readmeMod? ← resolveMod { path := "src/README.md", range := sampleRange }
    let texMod? ← resolveMod { path := texFile.toString, range := sampleRange }
    let escapeMod? ← resolveMod { path := "src/SiblingPkg/Escape.lean", range := sampleRange }
    let emptyMod? ← resolveMod { path := "   ", range := sampleRange }
    let dirMod? ← resolveMod { path := srcRoot.toString, range := sampleRange }
    ensure (relMod? == some `SiblingPkg.Chapter && relSrcRootMod? == some `SiblingPkg.Chapter &&
        absMod? == some `SiblingPkg.Chapter)
      s!"Expected SiblingPkg.Chapter for relative, relative-srcPath, and absolute in-search-path files, got rel={repr relMod?} relSrcPath={repr relSrcRootMod?} abs={repr absMod?}"
    ensure (staleAbsMod?.isNone && outsideAbsMod?.isNone && readmeMod?.isNone && texMod?.isNone &&
        escapeMod?.isNone && emptyMod?.isNone && dirMod?.isNone)
      s!"Expected none for stale/outside/non-.lean/escaping-symlink/empty/dir paths, got stale={repr staleAbsMod?} outside={repr outsideAbsMod?} readme={repr readmeMod?} tex={repr texMod?} escape={repr escapeMod?} empty={repr emptyMod?} dir={repr dirMod?}"

    -- 2. Valid unimported sibling chapter in `disk?` resolves via `statementTargetWith?`.
    let siblingTarget? ← Widget.statementTargetWith? env (some (mkDisk "src/SiblingPkg/Chapter.lean"))
      label resolveMod resolveUri
    let expectedUri := System.Uri.pathToUri (← IO.FS.realPath modFile)
    ensure (siblingTarget? == some (expectedUri, sampleRange))
      s!"Expected unimported sibling disk fallback to resolve to {expectedUri}, got {repr siblingTarget?}"

    -- 3. Stale nonexistent host-absolute, out-of-search-path, non-`.lean`, and escaping-symlink `disk?` paths are rejected.
    let staleTarget? ← Widget.statementTargetWith? env
      (some (mkDisk "/nonexistent-ci-host/repo/src/SiblingPkg/Chapter.lean"))
      label resolveMod resolveUri
    let outsideTarget? ← Widget.statementTargetWith? env
      (some (mkDisk outsideFile.toString))
      label resolveMod resolveUri
    let unownedRelTarget? ← Widget.statementTargetWith? env
      (some (mkDisk "outside/Foreign.lean"))
      label resolveMod resolveUri
    let nonLeanTarget? ← Widget.statementTargetWith? env
      (some (mkDisk "src/SiblingPkg/Chapter.tex"))
      label resolveMod resolveUri
    let escapeTarget? ← Widget.statementTargetWith? env
      (some (mkDisk "src/SiblingPkg/Escape.lean"))
      label resolveMod resolveUri
    ensure (staleTarget?.isNone && outsideTarget?.isNone && unownedRelTarget?.isNone &&
        nonLeanTarget?.isNone && escapeTarget?.isNone)
      s!"Stale/outside/unowned/non-.lean/escaping-symlink disk fallback must be rejected, got stale={repr staleTarget?} outside={repr outsideTarget?} rel={repr unownedRelTarget?} nonLean={repr nonLeanTarget?} escape={repr escapeTarget?}"

    -- 4. Already-loaded modules (both `env.mainModule` and imported modules) must NOT fall back to `disk?`.
    let importedMod := env.header.moduleNames[0]!
    let mainTarget? ← Widget.statementTargetWith? env (some (mkDisk "src/SiblingPkg/Chapter.lean"))
      label (fun _ => pure (some env.mainModule)) resolveUri
    let importedTarget? ← Widget.statementTargetWith? env (some (mkDisk "src/SiblingPkg/Chapter.lean"))
      label (fun _ => pure (some importedMod)) resolveUri
    ensure (mainTarget?.isNone && importedTarget?.isNone)
      s!"Already-loaded module disk fallback must be rejected, got main={repr mainTarget?} imported={repr importedTarget?}"

end Verso.VersoBlueprintTests.BlueprintWidget
