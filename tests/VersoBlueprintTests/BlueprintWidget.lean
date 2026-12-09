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

-- Verify `InfoTree` records `Data.NodeInfo` for both `@[blueprint]` and informal blocks,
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

  -- Verify syntax-range matching picks the innermost NodeInfo containing the cursor.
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

  -- Also verify real `@[blueprint]` attribute elaboration emits a `Data.NodeInfo` leaf with `decl?`.
  let prevTrees := (← getInfoState).trees
  let prevEnabled := (← getInfoState).enabled
  modifyInfoState fun st => { st with enabled := true, trees := PersistentArray.empty }
  try
    let cmd ← match Parser.runParserCategory (← getEnv) `command
        "@[blueprint \"widget.test.liveAttr\"] theorem liveAttrWidgetTest : True := trivial" with
      | .ok stx => pure stx
      | .error err => throwError "Failed to parse @[blueprint] test command: {err}"
    elabCommand cmd
    let trees := (← getInfoState).trees.toArray
    let infos := trees.flatMap fun tree =>
      (tree.deepestNodes fun _ctxt info _arr =>
        match info with
        | .ofCustomInfo ⟨_, data⟩ => data.get? Data.NodeInfo
        | _ => none).toArray
    unless infos.any (fun info =>
        info.label == Name.mkSimple "widget.test.liveAttr" &&
        info.decl?.any (fun d => d.getString! == "liveAttrWidgetTest")) do
      throwError "Expected @[blueprint] elaboration to record Data.NodeInfo with decl?; got {repr infos}"
  finally
    modifyInfoState fun st => { st with enabled := prevEnabled, trees := prevTrees }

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
-- live-preferred navigation locations, URI encoding, and manifest caching.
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

  let merged ← Widget.mergeGraphModelWith diskGraph liveModel importedMods modOfNode?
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

  -- Empty live + missing manifest: quiet empty state (no warnings, no graph).
  let emptyPayload ← Widget.computeGraphPayload {} importedMods none none
    (.error (IO.userError "no such file"))
  ensure (!emptyPayload.hasNodes && emptyPayload.warnings.isEmpty && emptyPayload.dot.isEmpty)
    s!"Empty non-Blueprint file with missing manifest must be quiet; got warnings={emptyPayload.warnings}"

  -- Empty live + existing unreadable manifest: must surface the error warning.
  let dummyStamp : Widget.ManifestStamp := { modified := { sec := 1, nsec := 0 }, byteSize := 42 }
  let corruptPayload ← Widget.computeGraphPayload {} importedMods none (some dummyStamp)
    (.error (IO.userError "invalid JSON"))
  ensure (!corruptPayload.hasNodes && corruptPayload.warnings.size == 1 &&
      hasSubstr corruptPayload.warnings[0]! "invalid JSON")
    "Corrupt manifest on disk must surface an explicit warning"

  -- Failed live capture + valid single-graph disk manifest: degrades cleanly to disk graph + warning,
  -- and strips web-page `URL=` hrefs from the Infoview DOT output.
  let linkedDiskGraph := mkDiskGraph #[{ mkNode diskOnlyLabel "Linked Disk" with href := some "chap.html#disk" }]
  let manifestFile : PreviewManifest.File := { graphs := #[linkedDiskGraph] }
  let degradedPayload ← Widget.computeGraphPayload {} importedMods
    (some (.error #[{ code := "capture-failed", subject := "widget.test", message := "broken source" }]))
    (some dummyStamp) (.ok (manifestFile, manifestFile.index))
  ensure (degradedPayload.hasNodes && !degradedPayload.dot.isEmpty &&
      !hasSubstr degradedPayload.dot "URL=" &&
      degradedPayload.warnings.any (hasSubstr · "capture-failed"))
    "Failed live capture must degrade to disk graph (without web URL= links) with capture diagnostic warning"

  -- Manifest with 0 or 2 graphs: warns instead of picking arbitrarily.
  let twoGraphs : PreviewManifest.File := { graphs := #[diskGraph, diskGraph] }
  let multiPayload ← Widget.computeGraphPayload {} importedMods none (some dummyStamp)
    (.ok (twoGraphs, twoGraphs.index))
  ensure (multiPayload.warnings.any (hasSubstr · "contains 2 dependency graphs"))
    "Manifest with multiple graphs must warn explicitly"

  -- Live source location takes precedence over stale manifest location; disk-only falls back to manifest.
  let liveLoc : Data.SourceLocation := {
    path := "/tmp/dir with space/LiveFile.lean"
    range := { start := { line := 10, character := 2 }, «end» := { line := 10, character := 20 } }
  }
  let staleLoc : Data.SourceLocation := {
    path := "/tmp/StaleFile.lean"
    range := { start := { line := 1, character := 0 }, «end» := { line := 1, character := 5 } }
  }
  let diskLoc : Data.SourceLocation := {
    path := "/tmp/Disk File #1.lean"
    range := { start := { line := 7, character := 0 }, «end» := { line := 7, character := 12 } }
  }
  let locState : Environment.State := {
    factRecords := [{
      id := { moduleName := `CurrentMod, producer := `blueprint.attribute, subject := `t, site := 0, slot := 0 }
      label := liveLabel
      priority := none
      source := some liveLoc
    }]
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
  let locs ← Widget.collectNodeLocations locState (some locManifest.index) #[
    mkNode liveLabel "Live" (previewKey? := some "statement:widget.live"),
    mkNode diskOnlyLabel "Disk" (previewKey? := some "statement:widget.diskOnly")
  ]
  let locOf (label : Name) := (locs.find? (·.1 == label)).map (·.2)
  ensure (locOf liveLabel == some (System.Uri.pathToUri liveLoc.path, liveLoc.range))
    s!"Expected live source location to beat stale manifest location; got {repr (locOf liveLabel)}"
  ensure (locOf diskOnlyLabel == some (System.Uri.pathToUri diskLoc.path, diskLoc.range))
    s!"Expected disk node to use manifest location; got {repr (locOf diskOnlyLabel)}"
  let encodedUri ← Widget.sourceLocationToUri diskLoc
  ensure (hasSubstr encodedUri "%20" && hasSubstr encodedUri "%23")
    s!"Expected URI escaping for spaces and '#', got {encodedUri}"

  -- Manifest cache reuse and invalidation on disk change / deletion.
  let tmpDir : System.FilePath := "/tmp" / s!"vbp-widget-test-{← IO.monoNanosNow}"
  IO.FS.createDirAll tmpDir
  let tmpManifest := tmpDir / PreviewManifest.manifestFilename
  try
    let file1 : PreviewManifest.File := { graphs := #[mkDiskGraph #[mkNode liveLabel "First"]] }
    IO.FS.writeFile tmpManifest (toJson file1).compress
    let (stamp1, res1) ← Widget.readManifestCached tmpManifest
    ensure (stamp1.isSome && res1.isOk) "Expected first cached manifest read to succeed"
    let (stamp2, res2) ← Widget.readManifestCached tmpManifest
    ensure (stamp2 == stamp1 && res2.isOk) "Expected second cached manifest read to hit cache"
    let file2 : PreviewManifest.File := {
      graphs := #[mkDiskGraph #[mkNode liveLabel "Second", mkNode diskOnlyLabel "Added"]]
    }
    IO.FS.writeFile tmpManifest (toJson file2).compress
    let (stamp3, res3) ← Widget.readManifestCached tmpManifest
    match res3 with
    | .ok (loaded, _) =>
      let nodeCount := (loaded.graphs[0]?.map (·.nodes.size)).getD 0
      ensure (stamp3 != stamp1 && loaded.graphs.size == 1 && nodeCount == 2)
        "Expected modified manifest to invalidate cache and reload"
    | .error err => throw (IO.userError s!"Expected reload after manifest update: {err}")
    IO.FS.removeFile tmpManifest
    let (stamp4, res4) ← Widget.readManifestCached tmpManifest
    ensure (stamp4.isNone && !res4.isOk) "Expected deleted manifest to return error and clear cache"
  finally
    try IO.FS.removeFile tmpManifest catch _ => pure ()
    try IO.FS.removeDir tmpDir catch _ => pure ()

end Verso.VersoBlueprintTests.BlueprintWidget
