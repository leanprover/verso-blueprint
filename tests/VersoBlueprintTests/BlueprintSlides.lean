/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.RelationRows
import Init.Data.Random
import VersoBlueprint.Slides
import VersoBlueprint.Site.BrowserAssets
import Verso.Doc.Concrete
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.BlueprintPreviewWiring.Shared

open VersoSlides

namespace Verso.VersoBlueprintTests.BlueprintSlides

open Verso
open Verso.Genre.Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared

#docs (Slides) blueprintNodeSlideFixture "Blueprint Node Slide" :=
:::::::
# Example Blueprint Node

{blueprint_node "addition_assoc" (siteBase := "blueprint")}
:::::::

#docs (Slides) staticBlueprintNodeSlideFixture "Static Blueprint Node Slide" :=
:::::::
# Static Blueprint Node

{blueprint_node "def:code.preview" (siteBase := "blueprint")}
:::::::

#docs (Genre.Manual) leanHoverSourceDoc "Lean hovers in prose and code" :=
:::::::
:::definition "def:lean.hovers"
The prose names {InlineLean.name}`Nat.succ`.
:::

```Informal.lean "def:lean.hovers"
def leanHoverPanel : Nat := Nat.pred 3
```
:::::::

#docs (Slides) leanHoverSlideFixture "Lean Hover Slide" :=
:::::::
# Lean Hovers

{blueprint_node "def:lean.hovers" (siteBase := "blueprint")}
:::::::

#docs (Slides) sideBySideBlueprintNodeSlideFixture "Side-by-Side Blueprint Node Slide" :=
:::::::
# Side-by-Side Blueprint Nodes

:::blueprint_side_by_side +boxed
{blueprint_node "def:graft.slide.left" -header (siteBase := "blueprint")}

{blueprint_node "def:graft.slide.right" -header (siteBase := "blueprint")}
:::
:::::::

#docs (Genre.Manual) slideMetadataPanelDoc "Slide Metadata Panel" :=
:::::::
:::tag "slides"
:::
:::tag "renderer"
:::

:::definition "def:slide.meta.panel" (tags := "slides, renderer") (effort := "small") (priority := "high")
Manifest-backed slide rendering should use the standard Blueprint block renderer.
:::
:::::::

/-- Proved, for the relation-row status test. -/
theorem slideStatusProved : 1 + 1 = 2 := rfl

/-- Unfinished, for the relation-row status test. -/
theorem slideStatusOpen : 2 + 2 = 4 := by sorry

#docs (Genre.Manual) slideRelationStatusDoc "Slide Relation Status" :=
:::::::
:::theorem "thm:slide.status.proved" (lean := "Verso.VersoBlueprintTests.BlueprintSlides.slideStatusProved")
A proved statement.
:::

:::theorem "thm:slide.status.open" (lean := "Verso.VersoBlueprintTests.BlueprintSlides.slideStatusOpen")
An unfinished statement.
:::

:::theorem "thm:slide.status.user"
Uses {uses "thm:slide.status.proved"}[] and {uses "thm:slide.status.open"}[].
:::
:::::::

#docs (Genre.Manual) slideGraftSourceDoc "Slide Blueprint Graft Sources" :=
:::::::
:::definition "def:graft.slide.left"
Slide left graft body.
:::

:::definition "def:graft.slide.right"
Slide right graft body.
:::
:::::::

private def blueprintNode (label key : String) : Informal.Graft.BlueprintNode where
  label := label
  facet := "statement"
  key := key
  displayLabel? := none
  compact := false
  siteBase? := some "blueprint"

private def manifestCodeEntry (key : String) : Informal.PreviewManifest.Entry where
  key := key
  targetKind := .leanDecl
  label := Lean.Name.mkSimple key
  facet := .statement
  title := key

private def htmlCacheEntry (key html : String) : Informal.PreviewManifest.HtmlCache.Entry where
  key := key
  html := html

private def manifestBlockEntry (key : String) (codeKeys : Array String) :
    Informal.PreviewManifest.Entry where
  key := key
  targetKind := .block
  label := Lean.Name.mkSimple key
  facet := .statement
  title := key
  leanCodePreviewKeys := codeKeys

private def dummySlidesCss (filename body : String) : VersoSlides.CssFile where
  filename
  contents := ⟨body⟩

private partial def freshSlidesSmokeRoot : IO System.FilePath := do
  let suffix ← IO.rand 0 1000000000000
  let root :=
    System.FilePath.mk ".lake" / "build" / "tmp" /
      "verso-blueprint-slides-smoke-test" / toString suffix
  if ← root.pathExists then
    freshSlidesSmokeRoot
  else
    pure root

private def buildPreviewDataFor (model : RenderModel)
    (doc : Doc.VersoDoc Genre.Manual) : IO Informal.PreviewManifest.Files :=
  buildManualPreviewDataFiles manualImpls doc (model := model)

private def writeSlidesPreviewDataFiles
    (root : System.FilePath)
    (files : Informal.PreviewManifest.Files) : IO System.FilePath := do
  files.writeTo root
  pure (root / Informal.PreviewManifest.manifestFilename)

-- A deck owns its whole marked folder. Refuse even an empty unmarked folder.
-- On a rebuild remove all added paths, without following a link to outside data.
#eval withCapturedModel fun model => do
  let files ← buildPreviewDataFor model leanCodeLinkPreviewDoc
  let root ← freshSlidesSmokeRoot
  let manifestPath ← writeSlidesPreviewDataFiles root files
  let deck := root / "slides"
  let render := Informal.Slides.slidesMainWithBlueprintPreviews
    { outputDir := deck } (previewManifest? := some manifestPath)
    staticBlueprintNodeSlideFixture.toPart (quiet := true)
  IO.FS.createDir deck
  let refused ← try
      discard render
      pure false
    catch error => pure (error.toString.contains "without a valid")
  unless refused && (← deck.readDir).isEmpty do
    throw <| IO.userError "Unmarked deck was replaced"
  IO.FS.removeDir deck
  unless (← render) == 0 do throw <| IO.userError "First slide publication failed"
  let outside := root / "outside"
  IO.FS.createDir outside
  IO.FS.writeFile (outside / "private") "keep"
  let link := deck / "link"
  discard <| IO.Process.run { cmd := "ln", args := #["-s", (← IO.FS.realPath outside).toString, link.toString] }
  let added := deck / "-verso-data" / "vir" / "extra.txt"
  IO.FS.writeFile added "user"
  let (warnings, code) ← IO.FS.withIsolatedStreams render
  unless code == 0 && warnings.contains "WARNING" && warnings.contains "link" &&
      warnings.contains "-verso-data/vir/extra.txt" && !warnings.contains "private" &&
      !(← added.pathExists) && !(← link.pathExists) &&
      (← IO.FS.readFile (outside / "private")) == "keep" do
    throw <| IO.userError s!"Wrong deck ownership behavior: {warnings}"

-- A deck keeps its chunks when the site's store cannot be read as a plain directory,
-- and drops them when the site genuinely has no store of that kind.
/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model leanCodeLinkPreviewDoc
    let root ← freshSlidesSmokeRoot
    let outDir := root / "slides"
    let manifestPath ← writeSlidesPreviewDataFiles root files
    let store := VersoBlueprint.declSnippetStore
    let siteStore := root / store.directory
    let deckChunks := files.declSnippetChunks.map
      (outDir / "-verso-data" / store.directory / ·.chunkName)
    let render := Informal.Slides.slidesMainWithBlueprintPreviews
      { outputDir := outDir } (previewManifest? := some manifestPath)
      staticBlueprintNodeSlideFixture.toPart (quiet := true)
    unless (← render) == 0 do return false
    let copied ← deckChunks.allM (·.pathExists)
    -- A late copy failure must preserve even the files written first by the renderer.
    IO.FS.writeFile (outDir / "index.html") "previous deck"
    IO.FS.rename siteStore (root / "snippets-real")
    discard <| IO.Process.run { cmd := "ln", args := #["-s", "snippets-real", siteStore.toString] }
    let failed ← try
        discard render
        pure false
      catch error => pure (hasSubstr error.toString "not a plain directory")
    let kept := (← deckChunks.allM (·.pathExists)) &&
      (← IO.FS.readFile (outDir / "index.html")) == "previous deck"
    let prose ← buildPreviewDataFor model slideGraftSourceDoc
    let newManifest ← writeSlidesPreviewDataFiles (root / "prose") prose
    let rc ← Informal.Slides.slidesMainWithBlueprintPreviews
      { outputDir := outDir } (previewManifest? := some newManifest)
      sideBySideBlueprintNodeSlideFixture.toPart (quiet := true)
    let dropped ← deckChunks.allM fun path => return !(← path.pathExists)
    unless rc == 0 && hasSubstr (← IO.FS.readFile (outDir / "index.html")) "Slide left graft body." do
      return false
    let names := #["decls-0-0.json", "decls-12-ff.json", "decls-01-ff.json", "decls-1-0ff.json",
      "decls-1-12345678901234567.json", "decls-1-FF.json", "bodies-1-ff.json", "decls-1-ff.txt"]
    pure <|
      !deckChunks.isEmpty && copied && failed && kept && dropped &&
        names.map store.isChunkName == #[true, true, false, false, false, false, false, false]

-- A code-only slide node has no parent record. Compact slides omit the panels.
#eval show IO Unit from do
  let node := blueprintNode "code" (PreviewCache.statementKey `code)
  let group := { manifestBlockEntry node.key #["panel"] with label := `code, codeOnlyPreview := true }
  let ctx := Graft.RenderContext.ofPreviewData?
    (some { previews := #[group, manifestCodeEntry "panel"] })
    (some { entries := #[htmlCacheEntry "panel" "<pre>slide code</pre>"] })
    (logError := fun msg => throw <| IO.userError msg)
  let full ← Informal.Slides.renderBlueprintSlideNode ctx node
  let compact ← Informal.Slides.renderBlueprintSlideNode ctx { node with compact := true }
  unless hasSubstr full.render "slide code" && !hasSubstr compact.render "slide code" &&
      hasSubstr compact.render "bp_slide_node_blueprint" do
    throw <| IO.userError "Slide did not preserve full and compact code-only rendering"

/-- info: true -/
#guard_msgs in
#eval
  let cfg := Informal.Slides.withBlueprintSlidesAssets {}
  let cfgAgain := Informal.Slides.withBlueprintSlidesAssets cfg
  let matchingHeads :=
    cfg.extraHead.filter fun html =>
      hasAllSubstr html.render [
        "<script type=\"module\"",
        Informal.Slides.blueprintSlideRuntimeModulePath
      ]
  matchingHeads.size == 1 &&
    cfgAgain.extraHead.size == cfg.extraHead.size

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    let root ← freshSlidesSmokeRoot
    let outDir := root / "slides"
    Informal.Site.BrowserAssets.writeBlueprintRuntimeModules (outDir / "-verso-data")
    Informal.Slides.writeBlueprintSlidesRuntimeModules outDir
    let runtime ← IO.FS.readFile
      (outDir / "-verso-data" / Informal.Slides.blueprintSlideRuntimeModuleFilename)
    let slides ← IO.FS.readFile
      (outDir / "-verso-data" / Informal.Slides.blueprintSlidesModulePath)
    pure <|
      hasAllSubstr runtime [
        "import { blueprintPageRuntime } from \"./blueprint-page-runtime.mjs\";",
        "import { start as startBlueprintSlides } from \"./Slides/blueprint-slides.mjs\";",
        "startBlueprintSlides(blueprintPageRuntime)"
      ] &&
      hasAllSubstr slides [
        "export function start(previewUtils",
        "preview.registerPreviewHydrator(\"slideBlueprintLinks\"",
        "preview.hydrate(node)",
        "data-bp-slide-href",
        "data-bp-slide-link"
      ] &&
      lacksAllSubstr slides [
        "window.VersoBlueprint.onRenderReady",
        "window.bpSlideNodeRuntime",
        "window.bpSlideNodeRuntimeConfig"
      ] &&
      !(← (outDir / "-verso-data" / "api").pathExists) &&
      (← (outDir / "-verso-data" / "Commands" / "graph.mjs").pathExists)

/-- info: true -/
#guard_msgs in
#eval
  let node := blueprintNode "def:code.preview" "def:code.preview--statement"
  Informal.Graft.BlueprintNode.fromAttrs? node.toAttrs == some node

/-- info: true -/
#guard_msgs in
#eval
  let node := blueprintNode "def:code.preview" "def:code.preview--statement"
  let attrs := node.toAttrs.filter (fun attr => attr.1 != "data-bp-preview-key")
  Informal.Graft.BlueprintNode.fromAttrs? attrs == none

/-- info: true -/
#guard_msgs in
#eval
  let node := { blueprintNode "def:code.preview" "def:code.preview--statement" with
    displayLabel? := some "Custom slide label" }
  let attrs := node.toAttrs
  Informal.Graft.BlueprintNode.fromAttrs? attrs == some node &&
    attrs.contains ("data-bp-display-label", "Custom slide label") &&
    !(attrs.any (fun attr => attr.1 == "data-bp-title"))

/-- info: true -/
#guard_msgs in
#eval
  let node := { blueprintNode "def:code.preview" "def:code.preview--statement" with
    showHeader := false }
  let attrs := node.toAttrs
  Informal.Graft.BlueprintNode.fromAttrs? attrs == some node &&
    attrs.contains ("data-bp-show-header", "false")

/-- info: true -/
#guard_msgs in
#eval
  let blockEntry := manifestBlockEntry "block" #["a", "b", "c"]
  let file : Informal.PreviewManifest.File := {
    previews := #[
      blockEntry,
      manifestCodeEntry "a",
      manifestCodeEntry "b",
      manifestCodeEntry "c"
    ]
  }
  let index := file.index
  (index.codeEntries blockEntry).map (·.key) == #["a", "b", "c"]

/-- info: true -/
#guard_msgs in
#eval
  let cfg := Informal.Slides.withBlueprintSlidesAssets {}
  let cfgAgain := Informal.Slides.withBlueprintSlidesAssets cfg
  cfg.extraCss.any (·.filename == Informal.Slides.blueprintSlidesCssFilename) &&
    cfg.extraHead.any (fun html =>
      hasSubstr html.render Informal.Slides.blueprintSlideRuntimeModulePath) &&
    cfg.extraJs.isEmpty &&
    cfgAgain.extraCss.size == cfg.extraCss.size &&
    cfgAgain.extraHead.size == cfg.extraHead.size &&
    cfgAgain.extraJs.size == cfg.extraJs.size

/-- info: true -/
#guard_msgs in
#eval
  show IO Bool from do
    try
      let _ ← Informal.Slides.slidesMainWithBlueprintPreviews
        { outputDir := ".lake/build/tmp/verso-blueprint-slides-config-collision",
          extraCss := #[dummySlidesCss "dup.css" "one", dummySlidesCss "dup.css" "two"] }
        (previewManifest? := none)
        staticBlueprintNodeSlideFixture.toPart
        (quiet := true)
      pure false
    catch ex =>
      let msg := toString ex
      pure <|
        hasSubstr msg "Filename collision in config" &&
          hasSubstr msg "dup.css" &&
          hasSubstr msg "extraCss" &&
          hasSubstr msg "text"

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model leanCodeLinkPreviewDoc
    let file := files.manifest
    let cache := files.htmlCache
    let blockKey := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:code.preview")
    let codeKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey `Nat.add
    let some blockEntry := file.previews.find? (fun entry => entry.key == blockKey)
      | return false
    let some blockHtml := (← previewBodyHtml? files blockKey)
      | return false
    let some codeEntry := file.findEntry? codeKey | return false
    let ctx ← Informal.Graft.RenderContext.ofFiles files
    let some codeHtml ← ctx.bodyHtml? codeEntry | return false
    let some ref := ctx.hovers? | return false
    let docs := (← ref.get).dedup.contentId.toArray
    pure <| (cache.findHtml? codeKey).isNone &&

        blockEntry.leanCodePreviewKeys.contains codeKey &&
        blockEntry.codeData.isSome &&
        hasSubstr blockHtml "Statement with an associated Lean declaration link" &&
        hasSubstr codeHtml "bp_external_decl_rendered" &&
        hasSubstr codeHtml "data-verso-hover=" &&
        !hasSubstr codeHtml "class=\"hover-info\"" &&
        !docs.isEmpty &&
        docs.all (fun doc => doc.1 >= Informal.PreviewManifest.HtmlCache.hoverIdStart) &&
        blockEntry.displayCaption == some "Definition" &&
        blockEntry.displayLabel.any (fun label => !label.trimAscii.isEmpty) &&
        file.previews.any (fun entry =>
          entry.key == codeKey &&
            match entry.targetKind with
            | .leanDecl => true
            | _ => false)

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model usedByPreviewDoc
    let cache := files.htmlCache
    let some owner := files.manifest.findEntry?
        (Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:used.target"))
      | return false
    let some codeKey := owner.leanCodePreviewKeys[0]? | return false
    let some codeEntry := files.manifest.findEntry? codeKey | return false
    let #[.inlineCode loc] := codeEntry.declPopupItems | return false
    let ctx ← Informal.Graft.RenderContext.ofFiles files
    let some codeHtml ← ctx.bodyHtml? codeEntry | return false
    let some ref := ctx.hovers? | return false
    let docs := (← ref.get).dedup.contentId.toArray
    pure <|
      loc.recordKey == codeKey && ctx.typedBodies.contains codeKey &&
        ctx.typedBodies.contains owner.key &&
        (cache.findHtml? codeKey).isNone &&
        hasSubstr codeHtml "class=\"hl lean block\"" &&
        hasSubstr codeHtml "examples" &&
        hasSubstr codeHtml "data-verso-hover=" &&
        !docs.isEmpty &&
        docs.all (fun doc => doc.1 >= Informal.PreviewManifest.HtmlCache.hoverIdStart) &&
        !hasSubstr codeHtml "<pre>def "

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model usedByPreviewDoc
    let file := files.manifest
    let blockKey := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:used.target")
    let some owner := files.manifest.findEntry?
        (Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:used.target"))
      | return false
    let some codeKey := owner.leanCodePreviewKeys[0]? | return false
    let some blockEntry := file.previews.find? (fun entry => entry.key == blockKey)
      | return false
    pure <|
      blockEntry.leanCodePreviewKeys.contains codeKey &&
        file.previews.any (fun entry =>
          entry.key == codeKey &&
            match entry.targetKind with
            | .inlineLeanCode => true
            | _ => false)

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model leanCodeLinkPreviewDoc
    let key := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:code.preview")
    let ctx ← Informal.Graft.RenderContext.ofFiles files
    let renderedHtml ← Informal.Slides.renderBlueprintSlideNode ctx
      (blueprintNode "def:code.preview" key)
    let rendered := renderedHtml.render
    pure <|
      hasSubstr rendered "data-bp-rendered=\"static\"" &&
        hasSubstr rendered "bp_slide_node_blueprint" &&
        hasSubstr rendered "bp_extra_slot_code" &&
        hasSubstr rendered "bp_code_panel_wrapper" &&
        hasSubstr rendered "data-bp-site-base=\"blueprint\"" &&
        hasSubstr rendered "href=\"#--informal-preview" &&
        !hasSubstr rendered "Loading Blueprint node"

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model slideMetadataPanelDoc
    let key := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:slide.meta.panel")
    let ctx ← Informal.Graft.RenderContext.ofFiles files
    let renderedHtml ← Informal.Slides.renderBlueprintSlideNode ctx
      (blueprintNode "def:slide.meta.panel" key)
    let rendered := renderedHtml.render
    pure <|
      hasSubstr rendered "class=\"bp_metadata_panel\"" &&
        hasSubstr rendered "slides" &&
        hasSubstr rendered "renderer" &&
        hasSubstr rendered "Effort" &&
        hasSubstr rendered "small" &&
        hasSubstr rendered "Priority" &&
        hasSubstr rendered "high"

-- Relation rows carry each related block's own heading mark, read from its captured
-- assessment: a proved block and an unfinished one must not share a mark.
/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model slideRelationStatusDoc
    let key := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "thm:slide.status.user")
    let ctx ← Informal.Graft.RenderContext.ofFiles files
    let renderedHtml ← Informal.Slides.renderBlueprintSlideNode ctx
      (blueprintNode "thm:slide.status.user" key)
    let rendered := renderedHtml.render
    -- Each related block's mark, by label, as the rows read it.
    let markOf (label : String) := (files.manifest.index.statusOf (Lean.Name.mkSimple label)).map
      fun status => (status.symbol, status.classSuffix)
    pure <|
      markOf "thm:slide.status.proved" == some ("✓", "proved") &&
      markOf "thm:slide.status.open" == some ("⚠", "warning") &&
      -- Rows carry the mark. The browser derives its class, symbol and meaning.
      (relationRows rendered).toOption.any fun rows =>
        rows.any (fun row => row.label == "thm:slide.status.proved" && row.status == some .proved) &&
        rows.any (fun row => row.label == "thm:slide.status.open" && row.status == some .warning)

-- A bodyless node has no preview entry; its relation row still gets the mark its
-- heading shows: no Lean code yet.
/-- info: true -/
#guard_msgs in
#eval
  let label := Lean.Name.mkSimple "bodyless.target"
  let node : Informal.PreviewManifest.NodeOccurrenceMetadata :=
    { (default : Informal.PreviewManifest.NodeOccurrenceMetadata) with label, title := "Bodyless" }
  let file : Informal.PreviewManifest.File :=
    { nodes := #[{ label, bodyless := some node, assessment := some default }] }
  match file.index.statusOf label with
  | some status => status.classSuffix == "absent" && status.symbol == "○"
  | none => false

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model groupPreviewDoc
    let file := files.manifest
    let key := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:group.target")
    let some entry := file.previews.find? (fun entry => entry.key == key)
      | return false
    let panels := file.index.panels entry.label
    let groupManifestOk :=
      match panels.siblings? entry.label with
      | some group =>
        group.declared &&
          group.entries.size == 2 &&
          !group.entries.any (fun related => related.label == entry.label)
      | none => false
    let usedByManifestOk :=
      match panels.usedBy[0]? with
      | some related =>
        panels.usedBy.size == 1 &&
          related.dependencies.any (·.facet == .statement)
      | none => false
    let ctx ← Informal.Graft.RenderContext.ofFiles files (manifest := file)
    let renderedHtml ← Informal.Slides.renderBlueprintSlideNode ctx
      (blueprintNode "def:group.target" key)
    let rendered := renderedHtml.render
    let some group := panels.group? | return false
    let some position := group.entries.findIdx? (·.label == entry.label) | return false
    let .ok rows := relationRows rendered | return false
    pure <|
      groupManifestOk &&
        usedByManifestOk &&
        hasSubstr rendered "bp_extra_slot_group" &&
        hasSubstr rendered "bp_extra_slot_used_by" &&
        hasSubstr rendered "bp_slide_group_wrap" &&
        hasSubstr rendered "bp_slide_used-by_wrap" &&
        -- The popup lists the whole group, as on Manual pages: both peers and the
        -- block itself, which is the one current row.
        hasSubstr rendered "data-bp-relation-eyebrow=\"Group · Preview group title. · 3 blocks\"" &&
        hasSubstr rendered s!"data-bp-relation-current-index=\"{position}\"" &&
        countSubstr rendered "data-bp-relation-current-index=" == 1 &&
        hasSubstr rendered "data-bp-relation-title=\"Preview group title.\"" &&
        rows.size == group.entries.size + panels.usedBy.size &&
        rows.all (·.status.isSome) &&
        hasSubstr rendered "class=\"bp-relation-entries\"" &&
        !hasSubstr rendered "bp_relation_item_active" &&
        !hasSubstr rendered "Loading Blueprint node"

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model missingGroupPreviewDoc
    let file := files.manifest
    let key := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:group.missing.target")
    let some entry := file.previews.find? (fun entry => entry.key == key)
      | return false
    let panels := file.index.panels entry.label
    let groupManifestOk :=
      match panels.siblings? entry.label with
      | some group => !group.declared && group.entries.size == 1
      | none => false
    let ctx ← Informal.Graft.RenderContext.ofFiles files (manifest := file)
    let renderedHtml ← Informal.Slides.renderBlueprintSlideNode ctx
      (blueprintNode "def:group.missing.target" key)
    let rendered := renderedHtml.render
    pure <|
      groupManifestOk &&
        hasSubstr rendered "bp_extra_slot_group" &&
        hasSubstr rendered "bp_relation_chip_warn" &&
        hasSubstr rendered "group declaration was found"

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model leanCodeLinkPreviewDoc
    let root ← freshSlidesSmokeRoot
    let outDir := root / "slides"
    let manifestPath ← writeSlidesPreviewDataFiles root files
    let rc ← Informal.Slides.slidesMainWithBlueprintPreviews
      { outputDir := outDir }
      (previewManifest? := some manifestPath)
      staticBlueprintNodeSlideFixture.toPart
      (quiet := true)
    if rc != 0 then
      return false
    let indexPath := outDir / "index.html"
    if !(← indexPath.pathExists) then
      return false
    let index ← IO.FS.readFile indexPath
    let copiedManifest := Informal.Slides.blueprintSlidesManifestPath outDir
    let copiedHtmlCache := Informal.Slides.blueprintSlidesHtmlCachePath outDir
    let normalizedKey := Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:code.preview")
    let slideRuntimePath := outDir / "-verso-data" / Informal.Slides.blueprintSlideRuntimeModuleFilename
    let slideRuntimeModulePath := outDir / "-verso-data" / Informal.Slides.blueprintSlidesModulePath
    pure <|
      (← copiedManifest.pathExists) &&
        (← copiedHtmlCache.pathExists) &&
        (← slideRuntimePath.pathExists) &&
        (← slideRuntimeModulePath.pathExists) &&
        hasSubstr index "data-bp-rendered=\"static\"" &&
        hasSubstr index "bp_slide_node_blueprint" &&
        hasSubstr index "bp_extra_slot_code" &&
        hasSubstr index s!"data-bp-preview-key=\"{normalizedKey}\"" &&
        hasSubstr index "data-bp-site-base=\"blueprint\"" &&
        hasSubstr index s!"src=\"{Informal.Slides.blueprintSlideRuntimeModulePath}\"" &&
        !hasSubstr index "blueprint-slides.js" &&
        hasSubstr index "href=\"#--informal-preview" &&
        !hasSubstr index "Loading Blueprint node"

/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model slideGraftSourceDoc
    let root ← freshSlidesSmokeRoot
    let outDir := root / "slides"
    let manifestPath ← writeSlidesPreviewDataFiles root files
    let rc ← Informal.Slides.slidesMainWithBlueprintPreviews
      { outputDir := outDir }
      (previewManifest? := some manifestPath)
      sideBySideBlueprintNodeSlideFixture.toPart
      (quiet := true)
    if rc != 0 then
      return false
    let indexPath := outDir / "index.html"
    if !(← indexPath.pathExists) then
      return false
    let index ← IO.FS.readFile indexPath
    pure <|
      hasSubstr index "bp_slide_side_by_side bp_slide_side_by_side_boxed" &&
        countSubstr index "data-bp-rendered=\"static\"" == 2 &&
        hasSubstr index "Slide left graft body." &&
        hasSubstr index "Slide right graft body." &&
        !hasSubstr index "Blueprint node not found" &&
        !hasSubstr index "Loading Blueprint node"

-- Detached slide decks carry the source project's TeX prelude both in the copied
-- manifest and in the generated slide page's `bpTexPreludeTable` script, with
-- `<` escaped as `\u003c` so a prelude cannot terminate the inline `<script>` tag.
/-- info: true -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let customPrelude := "\\def\\slidemacro{SlideRendered}</script><script>"
    let files ← buildManualPreviewDataFiles manualImpls slideGraftSourceDoc
      (model := { model with projectTexPreludeChunks := #[customPrelude] })
    let root ← freshSlidesSmokeRoot
    let outDir := root / "slides-tex-prelude"
    let manifestPath ← writeSlidesPreviewDataFiles root files
    let rc ← Informal.Slides.slidesMainWithBlueprintPreviews
      { outputDir := outDir }
      (previewManifest? := some manifestPath)
      sideBySideBlueprintNodeSlideFixture.toPart
      (quiet := true)
    if rc != 0 then
      return false
    let index ← IO.FS.readFile (outDir / "index.html")
    let copiedManifest ← IO.FS.readFile (Informal.Slides.blueprintSlidesManifestPath outDir)
    let copiedCache ← IO.FS.readFile (Informal.Slides.blueprintSlidesHtmlCachePath outDir)
    pure <|
      hasSubstr index "bpTexPreludeTable" &&
        hasSubstr index "slidemacro" &&
        hasSubstr index "\\u003c/script>" &&
        !hasSubstr index "SlideRendered}</script>" &&
        hasSubstr copiedManifest "slidemacro" &&
        !hasSubstr copiedCache "texPrelude"

-- Typed prose and code panels share the deck's hover table, so each token opens its own text.
/-- info: ok -/
#guard_msgs in
#eval withCapturedModel fun model => do
    let files ← buildPreviewDataFor model leanHoverSourceDoc
    let some entry := files.manifest.findEntry?
        (Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:lean.hovers"))
      | throw <| IO.userError "Missing the node"
    unless entry.typedBody.isSome do throw <| IO.userError "The prose is not typed"
    let root ← freshSlidesSmokeRoot
    let outDir := root / "slides-lean-hovers"
    let rc ← Informal.Slides.slidesMainWithBlueprintPreviews
      { outputDir := outDir }
      (previewManifest? := some (← writeSlidesPreviewDataFiles root files))
      leanHoverSlideFixture.toPart
      (quiet := true)
    unless rc == 0 do throw <| IO.userError "The deck failed"
    let index ← IO.FS.readFile (outDir / "index.html")
    let docs ← IO.ofExcept <| Lean.Json.parse (← IO.FS.readFile (outDir / "-verso-docs.json"))
    for name in ["Nat.succ", "Nat.pred"] do
      let before :: _ :: _ := index.splitOn s!">{name}</span>"
        | throw <| IO.userError s!"The deck does not show {name}"
      let some tag := (before.splitOn "data-verso-hover=\"").getLast?
        | throw <| IO.userError s!"{name} has no hover"
      let id := (tag.splitOn "\"")[0]!
      let text ← IO.ofExcept (docs.getObjValAs? String id)
      unless hasSubstr text name do
        throw <| IO.userError s!"{name} opens another hover: {text}"
    IO.println "ok"

end Verso.VersoBlueprintTests.BlueprintSlides
