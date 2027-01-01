/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.BlueprintPreviewWiring.Shared

namespace Verso.VersoBlueprintTests.BlueprintPreviewWiring.Summary

open Informal
open Verso.VersoBlueprintTests.Blueprint.Support
open Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared

private def sourceLocationOkWithPath
    (result : Informal.Data.SourceLocationResult) (needle : String) : Bool :=
  result.ok &&
    match result.location with
    | some location => hasSubstr location.path needle
    | none => false

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls previewWiringDoc (model := model)
    let removedTemplateBinderJs? := findRemovedTemplatePreviewBinderJs? st
    let inlineJs? := findInlinePreviewJs? st
    let mathJs? := findMathPreludeJs? st
    pure (
      !hasSubstr out "class=\"bp_summary_preview_store\"" &&
      !hasSubstr out "class=\"bp_summary_preview_tpl\"" &&
      !hasSubstr out "class=\"bp_label_preview_tpl\"" &&
      hasSubstr out "data-bp-template-preview-panel-class=\"bp_summary_preview_panel\"" &&
      hasSubstr out "bp_summary_preview_wrap_active" &&
      hasSubstr out "data-bp-preview-key=\"«def:preview.base»--statement\"" &&
      hasExtraCss st ".bp_preview_panel[hidden]" &&
      hasExtraCss st ".bp_preview_panel_heading" &&
      hasExtraCss st ".bp_preview_panel.bp_summary_preview_panel" &&
      !hasSubstr out "data-bp-tex-prelude=\"" &&
      !hasSubstr out "bp_preview_tex_prelude" &&
      !hasSubstr out "verso-tex-prelude" &&
      hasTemplatePreviewDescriptor out
        "bp_summary_preview_panel"
        "template.bp_summary_preview_tpl[data-bp-preview-label]"
        ".bp_summary_preview_wrap_active[data-bp-preview-label]"
        (allowHtmlCache := true) &&
      removedTemplateBinderJs?.isNone &&
      inlineJs?.isNone &&
      !hasExtraJs st "window.VersoBlueprint.onRenderReady" &&
      match mathJs? with
      | some mathJs =>
        hasSubstr mathJs "\\\\newcommand{\\\\previewmacro}{\\\\mathsf{Preview}}" &&
        !hasSubstr mathJs "window.VersoBlueprint.onRenderReady"
      | none => false
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let sources := ({} : SourceResolution.LakeSources).insert
      `VersoBlueprintTests.BlueprintPreviewWiring.Shared ((← workspaceRoot) / "tests")
    let model ← Informal.captureRenderModel (some sources)
    let files ← buildManualPreviewDataFiles manualImpls externalDocstringDedupDoc (model := model)
    let some blockEntry := files.manifest.findPrimaryBlockEntry? "def:external.docstring.one"
      | return false
    let codeKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey
      `Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared.externalDocstringDedupDecl
    let some codeEntry := files.manifest.findEntry? codeKey
      | return false
    pure (
      sourceLocationOkWithPath blockEntry.sourceLocation "Shared.lean" &&
        sourceLocationOkWithPath codeEntry.sourceLocation "Shared.lean"
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let files ← buildManualPreviewDataFiles manualImpls usedByPreviewDoc (model := model)
    let some owner := files.manifest.findEntry?
        (Informal.PreviewCache.statementKey (Lean.Name.mkSimple "def:used.target"))
      | return false
    let some codeKey := owner.leanCodePreviewKeys[0]? | return false
    let some codeEntry := files.manifest.findEntry? codeKey
      | return false
    pure <| sourceLocationOkWithPath codeEntry.sourceLocation "Shared.lean"

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls leanCodeLinkPreviewDoc (model := model)
    let inlineJs? := findInlinePreviewJs? st
    let previewKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey `Nat.add
    pure (
      countSubstr out s!"data-bp-preview-key=\"{previewKey}\"" >= 1 &&
      !hasSubstr out s!"data-bp-preview-key=\"{previewKey}\" data-bp-preview-fallback-label=" &&
      hasSubstr out "class=\"bp_summary_decl_list\"" &&
      -- The overview explains every status mark a page shows.
      hasSubstr out "class=\"bp_status_key\"" &&
      Informal.statusKey.all (fun entry => hasSubstr out entry.meaning) &&
      hasSubstr out "class=\"bp_inline_preview_ref\"" &&
      hasSubstr out "Nat.add</code>" &&
      !hasSubstr out "Lean code:" &&
      hasExtraCss st ".bp_inline_preview_panel" &&
      inlineJs?.isNone
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let out ← renderManualDocHtmlString manualImpls shortExternalNamePreviewDoc (model := model)
    let canonicalKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey
      `Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared.ShortExternalPreview.openedSummaryDecl
    let shortKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey
      (Lean.Name.mkSimple "openedSummaryDecl")
    pure (
      hasSubstr out "<code>openedSummaryDecl</code>" &&
      hasSubstr out s!"data-bp-preview-key=\"{canonicalKey}\"" &&
      !hasSubstr out s!"data-bp-preview-key=\"{shortKey}\""
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let (out, st) ← renderManualDocHtmlStringAndState manualImpls externalDocstringDedupDoc (model := model)
    let declName := `Verso.VersoBlueprintTests.BlueprintPreviewWiring.Shared.externalDocstringDedupDecl
    let previewKey := Informal.TraversalIndex.LeanCodePreviews.lookupKey declName
    let previewEntries := Informal.TraversalIndex.LeanCodePreviews.entries st
    let previewData? := previewEntries[0]?.bind fun
      | .ok stored => some (Lean.toJson stored.data).compress
      | .error _ => none
    let storedHtml? := (Informal.TraversalIndex.ExternalDeclSnippets.lookupSnippet? st declName).map fun
      (exports, snippet) => (Informal.DeclSnippet.renderDeclSnippetSelfContained exports snippet).render
    pure (
      countSubstr out s!"data-bp-preview-key=\"{previewKey}\"" >= 2 &&
      previewEntries.size == 1 &&
      (previewData?.any fun previewData =>
        !hasSubstr previewData "External declaration docstring dedup marker") &&
      (storedHtml?.any fun html =>
        hasSubstr html "External declaration docstring dedup marker")
    )

/-- info: true -/
#guard_msgs in
#eval
  show Lean.Elab.Term.TermElabM Bool from do
    let model ← Informal.captureRenderModel none
    let out ← renderManualDocHtmlString manualImpls proofFallbackSummaryDoc (model := model)
    let label := Lean.Name.mkSimple "thm:preview.proof_fallback"
    let proofKey := PreviewCache.proofKey label
    let statementKey := PreviewCache.statementKey label
    pure (
      hasSubstr out "bp_summary_preview_wrap_active" &&
      hasSubstr out s!"data-bp-preview-key=\"{proofKey}\"" &&
      !hasSubstr out s!"data-bp-preview-key=\"{statementKey}\""
    )

-- Each status mark has one meaning, so a symbol never says two things.
/-- info: true -/
#guard_msgs in
#eval
  let symbols := Informal.statusKey.map (·.symbol)
  Informal.statusKey.all (fun entry => !entry.meaning.isEmpty) &&
    symbols.all (fun symbol => (symbols.filter (· == symbol)).size == 1) &&
    Informal.StatusKeyEntry.requirementsOpen.meaning == "the Lean code checks, but something it relies on is unfinished"

end Verso.VersoBlueprintTests.BlueprintPreviewWiring.Summary
