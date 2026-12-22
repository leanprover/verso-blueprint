/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprintTests.BlueprintAttribute.ProofProvider
import VersoBlueprintTests.Blueprint.Support

open Lean Verso Informal Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintImportedProofGrafts

private def impls : ExtensionImpls := extension_impls%
private def label : Name := Name.mkSimple "attr.exported.theorem"
private def proofKey := PreviewCache.proofKey label
private def statementKey := PreviewCache.statementKey label

#docs (Genre.Manual) statement "Statement" :=
:::::::
{blueprint_node "attr.exported.theorem"}
:::::::

set_option verso.blueprint.foldProofBlocks true in
#docs (Genre.Manual) folded "Folded proof" :=
:::::::
{blueprint_node "attr.exported.theorem" (facet := "proof")}
:::::::

set_option verso.blueprint.foldProofBlocks false in
#docs (Genre.Manual) expanded "Expanded proof" :=
:::::::
{blueprint_node "attr.exported.theorem" (facet := "proof")}
:::::::

#docs (Genre.Manual) included "Included module" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.Provider}
:::::::

#docs (Genre.Manual) missing "No informal proof" :=
:::::::
{blueprint_node "attr.exported.definition" (facet := "proof")}

{blueprint_node "imported.proof.metadata" (facet := "proof")}

{blueprint_node "ordinary.nonattr.theorem" (facet := "proof")}
:::::::

#docs (Genre.Manual) cyclicProof "Cyclic proof graft" :=
:::::::
{blueprint_node "imported.proof.cycle" (facet := "proof")}
:::::::

/-- Attribute-backed node whose proof is added after the placement elaborates. -/
@[blueprint "late.imported.proof"]
theorem lateProofTarget : True := trivial

#docs (Genre.Manual) lateProofPlacement "Late proof placement" :=
:::::::
{blueprint_node "late.imported.proof" (facet := "proof")}
:::::::

private def frozenBeforeLateProof : Informal.BlueprintDocument :=
  .capture lateProofPlacement.toPart

#docs (Genre.Manual) lateProofProvider "Late proof provider" :=
:::::::
:::proof "late.imported.proof"
The *late informal argument* arrives after placement elaboration.
:::
:::::::

private def combine (docs : Array (Doc.VersoDoc Genre.Manual)) : Doc.VersoDoc Genre.Manual :=
  .mk (fun _ => { statement.toPart with content := #[], subParts := docs.map (·.toPart) }) "{}"

-- An import makes the proof available, but default/module placements remain
-- statement-only. Missing proof prose and non-attribute proofs do not fabricate
-- a preview or fall back to a compiled declaration.
#eval show IO Unit from do
  for doc in #[statement, included] do
    let (html, state) ← renderManualDocHtmlStringAndState impls doc
    unless (TraversalIndex.TraversalPreviews.entry? state statementKey).isSome &&
        (TraversalIndex.TraversalPreviews.entry? state proofKey).isNone &&
        !hasSubstr html "imported informal argument" do
      throw <| IO.userError "Default placement materialized an unrequested proof"
  let (html, state) ← renderManualDocHtmlStringAndState impls missing
  unless countSubstr html "Blueprint node not found" == 3 do
    throw <| IO.userError "Missing proof did not retain the unavailable-facet notice"
  for name in #["attr.exported.definition", "imported.proof.metadata", "ordinary.nonattr.theorem"] do
    let lbl := Name.mkSimple name
    unless (TraversalIndex.TraversalPreviews.entry? state (PreviewCache.proofKey lbl)).isNone &&
        (TraversalIndex.Nodes.renderedData? state lbl).isNone do
      throw <| IO.userError s!"Missing informal proof '{name}' acquired a fabricated preview or occurrence"

-- Graft-only rendering exercises persisted bodies across a transitive import.
-- Repeat and reorder placements, also mixing in the original provider document.
#eval show IO Unit from do
  for docs in #[#[folded], #[expanded], #[statement, folded], #[folded, statement],
      #[folded, expanded], #[expanded, folded], #[included, expanded],
      #[BlueprintAttribute.ProofProvider.proofDocument, expanded],
      #[expanded, BlueprintAttribute.ProofProvider.proofDocument]] do
    let (html, state) ← renderManualDocHtmlStringAndState impls (combine docs)
    let some preview := TraversalIndex.TraversalPreviews.entry? state proofKey
      | throw <| IO.userError "Imported proof was not materialized"
    unless preview.hasRenderedBody && hasSubstr html "<strong>imported informal argument</strong>" do
      throw <| IO.userError "Imported proof lost its structured body"
    let some id := preview.target | throw <| IO.userError "Proof has no destination"
    let some target := state.externalTags[id]?
      | throw <| IO.userError "Proof destination is unregistered"
    unless countSubstr html s!"id=\"{target.htmlId}\"" == 1 do
      throw <| IO.userError "Proof destination is missing or duplicated"
    let some data := TraversalIndex.Nodes.renderedData? state label
      | throw <| IO.userError "Proof lost its semantic node"
    unless data.proofUses.map (·.label) == #[Name.mkSimple "attr.exported.definition"] &&
        data.statementUses.isEmpty && data.globalCount == some 1 do
      throw <| IO.userError "Proof placement changed dependency axes or numbering"
    let files ← PreviewManifest.buildPreviewDataFiles impls (fun e => throw <| IO.userError e)
      (PreviewManifest.PreparedPreviewState.prepare state)
    let some entry := files.manifest.findEntry? proofKey
      | throw <| IO.userError "Missing exported proof"
    unless entry.href == some target.relativeLink &&
        entry.proofUses == data.proofUses && entry.statementUses.isEmpty do
      throw <| IO.userError "Exported proof changed its destination or dependencies"
    if let some statementEntry := files.manifest.findEntry? statementKey then
      unless entry.title == "Proof of " ++ statementEntry.title do
        throw <| IO.userError s!"Statement and proof acquired different numbers: {statementEntry.title}, {entry.title}"
    else
      unless (Resolve.resolveRenderedExternalDeclHref? state label
          ``BlueprintAttribute.Provider.exportedTheorem).isNone &&
          !hasSubstr html "bp_external_decl_item" do
        throw <| IO.userError "Proof-only placement advertised or displayed statement code"
    let node := ({ label := "attr.exported.theorem", facet := some "proof" } : Graft.BlueprintNodeConfig).toNode
    let cached ← Graft.renderNodeFromManifestCache {} (← Graft.RenderContext.ofFiles files) node
    unless hasSubstr cached.render "<strong>imported informal argument</strong>" &&
        entry.foldProofBlock == preview.foldProofBlock &&
        hasSubstr cached.render "<details class=\"bp_wrapper" == entry.foldProofBlock do
      throw <| IO.userError "Direct and cached imported proof disagree"
    let .ok restored := fromJson? (α := TraverseState) (toJson state)
      | throw <| IO.userError "Could not restore imported proof traversal state"
    let restoredFiles ← PreviewManifest.buildPreviewDataFiles impls (fun e => throw <| IO.userError e)
      (PreviewManifest.PreparedPreviewState.prepare restored)
    let restoredCached ← Graft.renderNodeFromManifestCache {}
      (← Graft.RenderContext.ofFiles restoredFiles) node
    unless restoredCached.render == cached.render do
      throw <| IO.userError "Restoring traversal state changed the imported proof body"

-- Occurrence-local folding does not depend on which placement wins selection.
#eval show IO Unit from do
  for docs in #[#[folded, expanded], #[expanded, folded]] do
    let html ← renderManualDocHtmlString impls (combine docs)
    unless countSubstr html "<strong>imported informal argument</strong>" == 2 &&
        countSubstr html "<details class=\"bp_wrapper" == 1 do
      throw <| IO.userError "Repeated proof placements lost local folding"

-- Late proof contributions are picked up lazily from the final RenderModel,
-- while a frozen pre-proof model stays isolated and keeps the missing notice.
#eval show IO Unit from do
  let (html, state) ← renderManualDocHtmlStringAndState impls lateProofPlacement
  let lateKey := PreviewCache.proofKey (Name.mkSimple "late.imported.proof")
  unless (TraversalIndex.TraversalPreviews.entry? state lateKey).isSome &&
      hasSubstr html "<strong>late informal argument</strong>" do
    throw <| IO.userError "Late proof contribution was not lazily materialized"
  let (frozenHtml, frozenState) ← renderManualDocHtmlStringAndState impls lateProofPlacement
    (model := frozenBeforeLateProof.model)
  unless (TraversalIndex.TraversalPreviews.entry? frozenState lateKey).isNone &&
      hasSubstr frozenHtml "Blueprint node not found" &&
      !hasSubstr frozenHtml "late informal argument" do
    throw <| IO.userError "Late proof contribution leaked into frozen pre-proof RenderModel"

-- Cyclic self-grafting proofs terminate and report a cycle diagnostic.
#eval show IO Unit from do
  let model : RenderModel := blueprint_render_model%
  let errors ← IO.mkRef (#[] : Array String)
  let _ ← traverseManualDocBlocksAndState impls cyclicProof
    (model := model) (logError := fun message => errors.modify (·.push message))
  let expected := "Cyclic Blueprint placement for '«imported.proof.cycle»' (proof) along active expansion path"
  unless (← errors.get) == #[expected] do
    throw <| IO.userError s!"Expected one cyclic proof placement diagnostic, got: {repr (← errors.get)}"

end Verso.VersoBlueprintTests.BlueprintImportedProofGrafts
