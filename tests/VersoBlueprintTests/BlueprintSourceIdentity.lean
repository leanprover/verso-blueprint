/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.Blueprint.Support

open Lean Verso Informal
open Verso.Genre Manual
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintSourceIdentity

def originalSource : Source.Ref := {
  document := "identity-paper"
  spans := #[{
    page := "12", anchor := "lem:original", citation := "Lemma 2.1(1)"
    text := some { path := "source/paper.tex", startLine := 41, endLine := 45 }
    pdf := some {
      path := "source/page-12.pdf", image := some "source/page-12.png"
      box := some {
        scale := 2, pageWidth := 1600, pageHeight := 2200
        xMin := 120, yMin := 240, xMax := 980, yMax := 520
      }
    }
  }]
}

set_option verso.blueprint.numbering "global" in
#docs (Manual) identityDoc "Independent source identities" :=
:::::::
:::source_document "identity-paper"
%%%
title := "Original paper"
pdf := "source/paper.pdf"
textRoot := "tests/fixtures/source-texts/source-identity"
%%%
:::

:::source_document "identity-notes"
%%%
title := "Independent notes"
kind := .text
textRoot := "tests/fixtures/source-texts/source-identity"
%%%
:::

:::lemma_ "source_identity_primary" (lean := "Nat.add_assoc")
%%%
source := originalSource
%%%
The first informal statement has its own Blueprint number.
:::

```md "source_identity_primary" (slot := statement)
An **informal representation**, not automatically an original excerpt.
```

:::lemma_ "source_identity_secondary" (lean := "Nat.add_assoc") (uses := "source_identity_primary")
%%%
source := { document := "identity-notes", spans := #[{
  anchor := "lem:original", citation := "Lemma 2.1(1)"
}] }
%%%
Another informal statement shares the Lean declaration, not the source identity.
:::

See {bpref "source_identity_primary"}[the first statement].

{blueprint_graph}
:::::::

private def model : RenderModel := blueprint_render_model%
private def impls : ExtensionImpls := extension_impls%

-- Edit only Level 1 before traversal. Keeping one authored AST fixes source-code
-- coordinates as well as the Level 2 bodies, labels, and Level 3 declarations.
private def withSource (source : Source.Ref) : IO (Doc.VersoDoc Manual) := do
  let rewrite (block : Doc.Block Manual) : Except String (Doc.Block Manual) :=
    block.rewriteOtherM
      (fun go container content => return .other container (← content.mapM go))
      (fun _ go container content => do
        let content ← content.mapM go
        if container.name == ``Informal.Block.informal then
          let occurrence ← fromJson? (α := BlockOccurrence) container.data
          if occurrence.label == `source_identity_primary then
            return .other { container with data := toJson { occurrence with sourceRef := some source } } content
        return .other container content)
  let .ok content := identityDoc.toPart.content.mapM rewrite
    | throw <| IO.userError "Could not replace fixture provenance"
  pure <| .mk (fun _ => { identityDoc.toPart with content }) "{}"

structure Snapshot where
  state : TraverseState
  files : PreviewManifest.Files
  html : String

def render (source : Source.Ref) : IO Snapshot := do
  let (html, state) ← renderManualDocHtmlStringAndState impls (← withSource source) (model := model)
  let files ← PreviewManifest.buildPreviewDataFiles impls
    (fun error => throw <| IO.userError error) (PreviewManifest.PreparedPreviewState.prepare state)
  pure { state, files, html }

def sourceCases : Array (String × Source.Ref) :=
  let span := originalSource.spans[0]!
  #[
    ("original", originalSource),
    ("anchor", { originalSource with spans := #[{ span with anchor := some "lem:revised" }] }),
    ("citation", { originalSource with spans := #[{ span with citation := some "Lemma 9.7" }] }),
    ("no-anchor", { originalSource with spans := #[{ span with anchor := none }] }),
    ("no-citation", { originalSource with spans := #[{ span with citation := none }] }),
    ("location", { originalSource with spans := #[{ span with
      page := none, text := some { path := "source/revised.tex", startLine := 80, endLine := 82 },
      pdf := none }] })
  ]

private def xrefTargets (state : TraverseState) : Except String Json := do
  let xref := PreviewManifest.buildPublicXrefJson state
  let domain ← xref.getObjVal? TraversalIndex.Nodes.domainName.toString
  let contents ← domain.getObjVal? "contents"
  return toJson (← #["source_identity_primary", "source_identity_secondary"].mapM fun label => do
    let targets ← contents.getObjValAs? (Array Json) label
    if targets.isEmpty then
      throw s!"Missing cross-reference destination for {label}"
    targets.mapM fun target => do
      return (← target.getObjValAs? String "address", ← target.getObjValAs? String "id"))

#eval show IO Unit from do
  let baseline ← render originalSource
  unless !baseline.files.graphs.isEmpty do
    throw <| IO.userError "Identity fixture must exercise a finalized graph"
  let some primary := baseline.files.manifest.findEntry? "source_identity_primary--statement"
    | throw <| IO.userError "Identity fixture has no primary statement"
  unless primary.title == "Lemma 1" &&
      (baseline.files.manifest.index.nodesByLabel.get? primary.label).any (! ·.originals.isEmpty) &&
      hasSubstr baseline.html "source: Lemma 2.1(1)" do
    throw <| IO.userError "Fixture must separate Blueprint numbering, source citation, and informal markup"
  let codeKey := TraversalIndex.LeanCodePreviews.lookupKey `Nat.add_assoc
  let some page := baseline.files.manifest.findEntry? codeKey
    | throw <| IO.userError "Missing declaration preview"
  let some location := page.sourceLocation.location
    | throw <| IO.userError "Missing declaration source location"
  let some snapshot := page.codeData.bind (·.externalDecls[0]?)
    | throw <| IO.userError "Missing declaration snapshot"
  unless snapshot.range?.isNone && snapshot.selectionRange?.isSome &&
      (primary.codeData.bind (·.externalDecls[0]?)).bind (·.range?) == some location.range do
    throw <| IO.userError "Declaration and occurrence ranges lost their distinct owners"
  let baselineTargets ← IO.ofExcept (xrefTargets baseline.state)
  for (name, source) in sourceCases do
    let result ← render source
    -- All semantic entry fields except provenance must be invariant, including
    -- labels, facets, titles, hrefs, Lean keys, code facts, and Level 2 markup.
    let identities (snapshot : Snapshot) := toJson <|
      snapshot.files.manifest.previews.map fun entry => { entry with sources := #[] }
    let targets ← IO.ofExcept (xrefTargets result.state)
    unless identities result == identities baseline &&
        toJson result.files.graphs == toJson baseline.files.graphs &&
        targets == baselineTargets do
      throw <| IO.userError s!"{name}: provenance changed semantic identity, graph status, or cross-references"
    for label in #[`source_identity_primary, `source_identity_secondary] do
      let some before := TraversalIndex.Nodes.renderedData? baseline.state label
        | throw <| IO.userError "Missing baseline node"
      let some after := TraversalIndex.Nodes.renderedData? result.state label
        | throw <| IO.userError "Missing changed node"
      unless toJson { before with sourceRef := none } == toJson { after with sourceRef := none } do
        throw <| IO.userError s!"{name}: changed numbering, occurrence location, or declaration associations"
      let some entry := result.files.manifest.findEntry? (PreviewCache.statementKey label)
        | throw <| IO.userError "Missing statement"
      unless entry.leanCodePreviewKeys.contains codeKey do
        throw <| IO.userError "Both nodes must retain their shared Lean declaration"
    let some changed := result.files.manifest.findEntry? primary.key
      | throw <| IO.userError "Missing changed statement"
    let some code := result.files.manifest.findEntry? codeKey
      | throw <| IO.userError "Missing shared Lean preview"
    unless changed.sources == #[source] && code.sources.size == 2 &&
        code.sources.contains source && code.sources.any (·.document == "identity-notes") do
      throw <| IO.userError s!"{name}: lost provenance, document qualification, or shared-declaration aggregation"
    let expectedChip := source.spans[0]!.citation.map (s!"source: {·}") |>.getD "source 1"
    unless hasSubstr result.html s!">{expectedChip}<" &&
        (name == "original" || result.html != baseline.html) do
      throw <| IO.userError s!"{name}: provenance presentation did not change"
  -- Programmatically supplied `Source.Ref` with an absolute host PDF path must be diagnosed
  -- and excluded from the published manifest JSON.
  let absPdfSource : Source.Ref := {
    document := "identity-paper"
    spans := #[{ pdf := some { path := "/home/example/private/page.pdf" } }]
  }
  let (_, badState) ← renderManualDocHtmlStringAndState impls (← withSource absPdfSource) (model := model)
  let badErrors ← IO.mkRef (#[] : Array String)
  let badFiles ← PreviewManifest.buildPreviewDataFiles impls
    (fun err => badErrors.modify (·.push err)) (PreviewManifest.PreparedPreviewState.prepare badState)
  let badErrors ← badErrors.get
  let badJson := (toJson badFiles.manifest).compress
  unless !badErrors.isEmpty && !hasSubstr badJson "/home/example/private/page.pdf" do
    throw <| IO.userError s!"Programmatic absolute PDF path was not rejected/excluded: errors={badErrors}"
  -- A known module and declaration range alone do not verify a file.
  let some preview := TraversalIndex.LeanCodePreviews.entry? baseline.state codeKey
    | throw <| IO.userError "Missing shared declaration preview"
  let .externalDecl decl := preview.source
    | throw <| IO.userError "Expected an external declaration"
  unless decl.range?.isSome do
    throw <| IO.userError "The unresolved-source fixture needs a real range"
  let unresolved := { decl with provenance := .outWorkspace `Missing.Claims none, sourceHref? := none }
  let unresolvedState := TraversalIndex.LeanCodePreviews.saveData baseline.state codeKey
    (toJson { preview with source := .externalDecl unresolved })
  let unresolvedFiles ← PreviewManifest.buildPreviewDataFiles impls
    (fun err => throw <| IO.userError err) (PreviewManifest.PreparedPreviewState.prepare unresolvedState)
  let some entry := unresolvedFiles.manifest.findEntry? codeKey
    | throw <| IO.userError "Unresolved source removed the declaration preview"
  unless !entry.sourceLocation.ok && entry.sourceLocation.location.isNone &&
      entry.sourceLocation.error.isSome do
    throw <| IO.userError s!"Unverified source became a concrete location: {repr entry.sourceLocation}"
  -- Imported chapter block whose producer-relative path matches a file in the consumer
  -- workspace must be resolved against its owning module rather than binding to the
  -- consumer's same-named file.
  let producerTmp : System.FilePath := "/tmp" / s!"vbp-imported-chapter-{← IO.monoNanosNow}"
  let producerOleanDir := producerTmp / ".lake" / "build" / "lib" / "lean"
  let producerFile := producerTmp / "tests" / "VersoBlueprintTests" / "BlueprintSourceIdentity.lean"
  let savedSearchPath ← Lean.searchPathRef.get
  try
    IO.FS.createDirAll producerOleanDir
    IO.FS.createDirAll (producerFile.parent.getD producerTmp)
    IO.FS.writeFile (producerOleanDir / "ProducerShadowChapter.olean") ""
    IO.FS.writeFile producerFile "-- producer shadow chapter\n"
    Lean.searchPathRef.set (producerOleanDir :: savedSearchPath)
    let some origEntry := TraversalIndex.TraversalPreviews.entry? baseline.state primary.key
      | throw <| IO.userError "Missing baseline preview entry for imported-chapter test"
    let importedEntry : PreviewCache.Entry := {
      origEntry with
      sourceModule? := some `ProducerShadowChapter
      sourceLocation := Data.SourceLocationResult.found {
        path := "tests/VersoBlueprintTests/BlueprintSourceIdentity.lean"
        range := { start := { line := 0, character := 0 }, «end» := { line := 0, character := 1 } }
      }
    }
    let importedState :=
      TraversalIndex.TraversalPreviews.saveData baseline.state primary.key (toJson importedEntry)
    let importedFiles ← PreviewManifest.buildPreviewDataFiles impls
      (fun _ => pure ()) (PreviewManifest.PreparedPreviewState.prepare importedState)
    let some pubEntry := importedFiles.manifest.findEntry? primary.key
      | throw <| IO.userError "Missing exported imported-chapter entry"
    unless !pubEntry.sourceLocation.ok && pubEntry.sourceLocation.location.isNone do
      throw <| IO.userError
        s!"Imported chapter block bound to consumer file instead of marking outside-workspace location unavailable: {repr pubEntry.sourceLocation}"
  finally
    Lean.searchPathRef.set savedSearchPath
    try IO.FS.removeDirAll producerTmp catch _ => pure ()

end Verso.VersoBlueprintTests.BlueprintSourceIdentity
