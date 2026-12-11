/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprintTests.Blueprint.Support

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

private def mkDiskGraph (nodes : Array Graph.NodeData)
    (groups : Array Graph.GroupMetadata := #[]) : Graph.GraphData :=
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
-- and `findCursorLabel` resolves cursor positions inside both syntax ranges and formal declaration bodies.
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
  let foundDecl := Widget.findCursorLabel env declTree fileMap formalPos
  unless foundDecl == some (Name.mkSimple "widget.test.formal") do
    throwError "Expected declaration-range cursor lookup to find widget.test.formal, got {foundDecl}"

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
  unless Widget.findCursorLabel env nestedTree synthMap innerPos == some (Name.mkSimple "widget.inner") do
    throwError "Expected deepest nested NodeInfo to win inside inner syntax range"
  unless Widget.findCursorLabel env nestedTree synthMap outerPos == some (Name.mkSimple "widget.outer") do
    throwError "Expected outer NodeInfo to win outside inner syntax range"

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
  let formalLabel := Name.mkSimple "widget.test.formal"
  let informalLabel := Name.mkSimple "widget.test.informal"
  unless (Widget.liveSourceLocation? state formalLabel).isSome do
    throwError "Expected live source location for @[blueprint] node {formalLabel}"
  unless (Widget.liveSourceLocation? state informalLabel).isSome do
    throwError "Expected live source location for informal block node {informalLabel}"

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
  ensure (!emptyPayload.hasNodes && emptyPayload.warnings.isEmpty && emptyPayload.notes.isEmpty && emptyPayload.dot.isEmpty)
    s!"Empty non-Blueprint file with missing manifest must be quiet; got warnings={emptyPayload.warnings}"

  -- Missing manifest on a Blueprint-active check: informational note (not a warning).
  let dummyStamp : Widget.ManifestStamp := { modified := { sec := 1, nsec := 0 }, byteSize := 42 }
  let missingManifestModel ← Widget.computeGraphModel {} importedMods none (some dummyStamp)
    (.error (.noFileOrDirectory "_out/site/html-multi/-verso-data/blueprint-manifest.json" 2 "no such file"))
  let missingManifestPayload := Widget.projectGraphView missingManifestModel { pos := { line := 0, character := 0 } }
  ensure (missingManifestPayload.warnings.isEmpty && missingManifestPayload.notes.size == 1 &&
      missingManifestPayload.notes.any (fun n => hasSubstr n.message "Showing live nodes only"))
    s!"Missing manifest must emit a muted note rather than a warning; got warnings={missingManifestPayload.warnings}, notes={missingManifestPayload.notes.size}"

  -- Empty live + existing unreadable manifest: must surface the error warning.
  let corruptModel ← Widget.computeGraphModel {} importedMods none (some dummyStamp)
    (.error (IO.userError "invalid JSON"))
  let corruptPayload := Widget.projectGraphView corruptModel { pos := { line := 0, character := 0 } }
  ensure (!corruptPayload.hasNodes && corruptPayload.warnings.size == 1 &&
      hasSubstr corruptPayload.warnings[0]! "invalid JSON")
    "Corrupt manifest on disk must surface an explicit warning"

  -- Failed live capture + valid single-graph disk manifest: degrades cleanly to disk graph + warning,
  -- and omits web-page `URL=` hrefs via `toDotWith (includeLinks := false)`.
  let linkedDiskGraph := mkDiskGraph #[{ mkNode diskOnlyLabel "Linked Disk" with href := some "chap.html#disk" }]
  let manifestFile : PreviewManifest.File := { graphs := #[linkedDiskGraph] }
  let degradedModel ← Widget.computeGraphModel {} importedMods
    (some (.error #[{ code := "capture-failed", subject := "widget.test", message := "broken source" }]))
    (some dummyStamp) (.ok (Widget.DiskGraphSnapshot.ofFile manifestFile))
  let degradedPayload := Widget.projectGraphView degradedModel { pos := { line := 0, character := 0 } }
  ensure (degradedPayload.hasNodes && !degradedPayload.dot.isEmpty &&
      !hasSubstr degradedPayload.dot "URL=" &&
      degradedPayload.warnings.any (hasSubstr · "capture-failed"))
    "Failed live capture must degrade to disk graph (without web URL= links) with capture diagnostic warning"

  -- Verify `GraphModel.toDotWith` keeps links by default and omits them when `includeLinks := false`.
  let linkedModel := linkedDiskGraph.toModel
  ensure (hasSubstr (linkedModel.toDotWith { direction := .TB }) "URL=\"chap.html#disk\"")
    "Expected GraphModel.toDotWith to emit URL= links by default"
  ensure (!hasSubstr (linkedModel.toDotWith { direction := .TB } (includeLinks := false)) "URL=")
    "Expected GraphModel.toDotWith (includeLinks := false) to omit URL= links"

  -- Manifest with 0 graphs derives the full project GraphModel from `nodes`, `groups`, and `frontier.uses`,
  -- including statement/proof edges, bodyless nodes, group metadata, and unknown-reference placeholders.
  let mfDef := Name.mkSimple "manifest.def"
  let mfThm := Name.mkSimple "manifest.thm"
  let mfMissing := Name.mkSimple "manifest.missing"
  let mfGroup := Name.mkSimple "manifest.group"
  let mkFrontierEdge (srcNode srcRole dstNode : Name) (defaultVisible : Bool := true) :
      Informal.Frontier.UseEdge := {
    source := { node := srcNode, origin := `verso, format := `prose, role := srcRole }
    authoredSelector := .bare dstNode
    selectedTargets := #[]
    edgePurpose := .validation
    resolutionOutcome := {}
    origin := .manual
    intent := .regular
    defaultVisible
  }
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
    frontier := {
      uses := #[
        mkFrontierEdge mfThm `statement mfDef true,
        mkFrontierEdge mfThm `proof mfMissing true,
        mkFrontierEdge mfThm `statement (Name.mkSimple "manifest.hidden") false
      ]
    }
    graphs := #[]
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
  ensure (zeroGraphPayload.hasNodes && zeroGraphPayload.totalNodes == 3 && zeroGraphPayload.warnings.isEmpty)
    s!"0-graph manifest must render derived project graph without warnings; got total={zeroGraphPayload.totalNodes}, warnings={zeroGraphPayload.warnings}"

  -- Multi-graph manifests derive the authoritative project graph from `File.toGraphModel`.
  let multiGraphWithNodes : PreviewManifest.File := {
    zeroGraphManifest with
      graphs := #[mkDiskGraph #[mkNode mfDef "Chap1"], mkDiskGraph #[mkNode mfThm "Chap2"]]
  }
  let multiWithNodesSnap := Widget.DiskGraphSnapshot.ofFile multiGraphWithNodes
  ensure (multiWithNodesSnap.model.nodes.size == 3)
    s!"Expected multi-graph manifest with nodes catalog to derive 3 nodes; got {multiWithNodesSnap.model.nodes.size}"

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

  -- Manifest path discovery (`html-single` fallback) and cache reuse / invalidation / deletion.
  let tmpDir : System.FilePath := "/tmp" / s!"vbp-widget-test-{← IO.monoNanosNow}"
  IO.FS.createDirAll tmpDir
  let multiManifest := tmpDir / "html-multi.json"
  let singleManifest := tmpDir / "html-single.json"
  try
    let file1 : PreviewManifest.File := { graphs := #[mkDiskGraph #[mkNode liveLabel "First"]] }
    IO.FS.writeFile singleManifest (toJson file1).compress
    let chosen1 ← Widget.resolveManifestPath #[multiManifest, singleManifest]
    ensure (chosen1 == singleManifest)
      s!"Expected fallback to existing html-single manifest; got {chosen1}"

    let (stamp1, res1) ← Widget.readDiskGraphCached singleManifest
    ensure (stamp1.isSome && res1.isOk) "Expected first cached disk graph read to succeed"
    let (stamp2, res2) ← Widget.readDiskGraphCached singleManifest
    ensure (stamp2 == stamp1 && res2.isOk) "Expected second cached disk graph read to hit cache"
    let file2 : PreviewManifest.File := {
      graphs := #[mkDiskGraph #[mkNode liveLabel "Second", mkNode diskOnlyLabel "Added"]]
    }
    IO.FS.writeFile singleManifest (toJson file2).compress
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
    ensure (v1.hasNodes && v1.totalNodes == 7 && v1.shownNodes == 3 && v1.locs.size == 3 && v1.focusInGraph)
      s!"Expected 1-hop view to slice locs & nodes to 3/7; got shown={v1.shownNodes}, total={v1.totalNodes}, locs={v1.locs.size}"
    ensure (!hasSubstr v1.dot "khop.sibling" && !hasSubstr v1.dot "khop.isolated")
      "Expected 1-hop DOT to exclude nodes outside the neighborhood"

    let vUp := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, upstreamHops := some 2, downstreamHops := some 0
    }
    ensure (vUp.shownNodes == 3 && vUp.locs.size == 3 &&
        hasSubstr vUp.dot "khop.root" && !hasSubstr vUp.dot "khop.child")
      s!"Expected upstream-only 2-hop view to contain root/hub/focus only; got shown={vUp.shownNodes}"

    let vDown := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, upstreamHops := some 0, downstreamHops := some 1
    }
    ensure (vDown.shownNodes == 2 && vDown.locs.size == 2 &&
        hasSubstr vDown.dot "khop.child" && !hasSubstr vDown.dot "khop.hub")
      s!"Expected downstream-only 1-hop view to contain focus/child only; got shown={vDown.shownNodes}"

    let vUnboundedReach := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, fullGraph := false, upstreamHops := none, downstreamHops := none
    }
    ensure (vUnboundedReach.totalNodes == 7 && vUnboundedReach.shownNodes == 5 &&
        !hasSubstr vUnboundedReach.dot "khop.isolated" && !hasSubstr vUnboundedReach.dot "khop.sibling")
      s!"Expected unbounded directed reachability (fullGraph=false) to exclude disconnected and sibling nodes (5/7); got shown={vUnboundedReach.shownNodes}"

    let vFileFallback := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := none, upstreamHops := some 1, downstreamHops := some 1
    }
    ensure (vFileFallback.shownNodes == 3 && !vFileFallback.focusInGraph)
      s!"Expected focus=none with fileNodes=[focus] to seed 1-hop neighborhood (3 nodes); got {vFileFallback.shownNodes}"

    let vAll := Widget.projectGraphView cachedKhop {
      pos := zeroPos, focus := some nFocus, fullGraph := true, upstreamHops := none, downstreamHops := none
    }
    ensure (vAll.totalNodes == 7 && vAll.shownNodes == 7 && vAll.locs.size == 7 &&
        hasSubstr vAll.dot "khop.isolated")
      s!"Expected fullGraph=true view to include all 7 nodes (including disconnected component); got shown={vAll.shownNodes}, locs={vAll.locs.size}"

    -- Verify `GraphNode.displayLabel` uses readable `Label.publicString` on fallback (`none`)
    -- while preserving explicit authored display labels verbatim.
    let colonLabel := Name.mkSimple "thm:Cohn-Elkies-periodic"
    let fallbackNode : Graph.GraphNode String := {
      label := colonLabel, displayLabel? := none, deps := #[], fillcolor := "#ffffff"
    }
    ensure (fallbackNode.displayLabel == "thm:Cohn-Elkies-periodic")
      s!"Expected displayLabel fallback to strip guillemets; got {repr fallbackNode.displayLabel}"
    let explicitNode : Graph.GraphNode String := {
      label := colonLabel
      displayLabel? := some "  «thm:Cohn-Elkies-periodic»  "
      deps := #[]
      fillcolor := "#ffffff"
    }
    ensure (explicitNode.displayLabel == "  «thm:Cohn-Elkies-periodic»  ")
      s!"Expected explicit displayLabel? override to be preserved verbatim; got {repr explicitNode.displayLabel}"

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
  pure ()

-- Verify base64 encoding, embedded VIR widget manifest/bundle extraction, and Manual detection.
#eval show IO Unit from do
  ensure (Widget.base64Encode ByteArray.empty == "") "Expected empty base64Encode"
  ensure (Widget.base64Encode "f".toUTF8 == "Zg==") "Expected 1-byte base64Encode"
  ensure (Widget.base64Encode "fo".toUTF8 == "Zm8=") "Expected 2-byte base64Encode"
  ensure (Widget.base64Encode "foo".toUTF8 == "Zm9v") "Expected 3-byte base64Encode"
  ensure (Widget.base64Encode "foobar".toUTF8 == "Zm9vYmFy") "Expected 6-byte base64Encode"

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
  let parsedManifest ← match Json.parse bundle.runtimeManifestJson with
    | .ok j => pure j
    | .error err => throw (IO.userError s!"Invalid runtimeManifestJson: {err}")
  ensure ((parsedManifest.getObjValAs? String "contentId").toOption == some bundle.runtimeContentId)
    "Expected runtimeManifestJson.contentId to match runtimeContentId"

end Verso.VersoBlueprintTests.BlueprintWidget
