/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintCodeRenderMatrix

open Lean
open Informal
open Informal.Data
open Verso.VersoBlueprintTests.Blueprint.Support

private def provedExternalRef (name : Lean.Name) (kind : Data.NodeKind := .definition) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      provedStatus := some .proved
      present := true
      kind
  }

private def sorryExternalRef (name : Lean.Name) (kind : Data.NodeKind := .theorem) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := true
      kind
      provedStatus := some (.incomplete { knownSorry := #[{ location := .proof, refs? := some 1 }] })
  }

private def axiomExternalRef (name : Lean.Name) (kind : Data.NodeKind := .theorem) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := true
      kind
      provedStatus := some .axiomLike
  }

private def missingExternalRef (name : Lean.Name) (kind : Data.NodeKind := .definition) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := false
      kind
  }

private def renderFailedExternalRef (name : Lean.Name) (kind : Data.NodeKind := .theorem) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := true
      kind
      provedStatus := some .proved
      render := .error (.exception name "synthetic render failure")
  }

private def statementData (label : Name) (kind : Data.NodeKind) (source : Option BlockCodeData) : BlockData :=
  {
    kind := kind
    codeData := source
    label
    count := 1
  }

private def inlineCode (declStatus : Data.ProvedStatus) (kind : Data.DeclarationKind := .defn) :
    InlineCodeBlocks :=
  #[{
    blockId := `matrix.inline
    label := `inline.status
    definedDefs := #[{ name := `Inline.status, kind, provedStatus := declStatus }]
  }]

private def codeEntryHtml (label : Name) (kind : Data.NodeKind) (source : Option BlockCodeData) : String :=
  let data := statementData label kind source
  (CodeSummary.renderParts data { source } (fun _ => none)).codeEntry.render

private def codeEntryHtmlWithAssessment (label : Name) (kind : Data.NodeKind)
    (source : Option BlockCodeData) (assessment : Realizations.NodeAssessment) : String :=
  let data := { (statementData label kind source) with assessment := some assessment }
  (CodeSummary.renderParts data { source } (fun _ => none)).codeEntry.render

private def panelIndicatorHtml (label : Name) (source : BlockCodeData) : String :=
  (CodeSummary.renderPanelIndicator label { source := some source } (fun _ => none)).indicator.render

/-- info: true -/
#guard_msgs in
#eval!
  let inlineProvedHtml := codeEntryHtml `inline.proved .definition (some { literateDeclarations := (inlineCode .proved).literateDeclarations })
  let inlineSorryHtml := codeEntryHtml `inline.sorry .definition (some { literateDeclarations := (inlineCode (.incomplete { knownSorry := #[{ location := .proof, refs? := some 1 }] })).literateDeclarations })
  let axiomCode := (inlineCode .axiomLike .axiom).literateDeclarations
  let inlineAxiomHtml := codeEntryHtml `inline.axiom .definition (some { literateDeclarations := axiomCode })
  hasSubstr inlineProvedHtml "bp_code_link_status_warning" &&
    hasSubstr inlineSorryHtml "bp_code_link_status_warning" &&
    hasSubstr inlineAxiomHtml "bp_code_link_status_warning" &&
    -- Each declaration shows its kind in the popup row and the tooltip. An axiom's row
    -- leaves it out, since its status already says axiom-like.
    hasSubstr inlineProvedHtml "<span class=\"bp_code_decl_kind\">definition</span>" &&
    !hasSubstr inlineAxiomHtml "bp_code_decl_kind" &&
    hasSubstr inlineAxiomHtml "axiom-like (no body)" &&
    hasSubstr (panelIndicatorHtml `inline.axiom { literateDeclarations := axiomCode })
      "Lean declarations: Inline.status (axiom)" &&
    hasSubstr inlineProvedHtml "Validation unavailable" &&
    hasSubstr inlineProvedHtml "bp_code_status_symbol" &&
    hasSubstr inlineProvedHtml ">?</span>" &&
    hasSubstr (codeEntryHtml `inline.absent .definition none) "bp_code_link_status_absent"

/-- info: true -/
#guard_msgs in
#eval!
  hasSubstr
      (codeEntryHtml `external.missing .definition (some { externalDecls := #[missingExternalRef `Ext.missing] }))
      "bp_code_link_status_warning"

/-- info: true -/
#guard_msgs in
#eval!
  hasSubstr
      (codeEntryHtml `external.axiom .theorem (some { externalDecls := #[axiomExternalRef `Ext.axiom] }))
      "bp_code_link_status_warning"

/-- info: true -/
#guard_msgs in
#eval!
  let externalRenderFailHtml := codeEntryHtml `external.render_fail .theorem (some { externalDecls := #[renderFailedExternalRef `Ext.renderFail] })
  hasSubstr externalRenderFailHtml "bp_code_link_status_warning" &&
    hasSubstr externalRenderFailHtml "bp_code_render_warning_badge" &&
    appearsBefore externalRenderFailHtml "bp_code_render_warning_badge" "bp_code_status_symbol"

-- This MOCK transport assessment is test data, not provider success. It controls
-- the heading while declaration display snapshots remain visibly separate.
/-- info: true -/
#guard_msgs in
#eval!
  let blocks := #[{
    blockId := `matrix.siblings
    label := `matrix.siblings
    definedTheorems := #[
      { kind := .thm, name := `Matrix.checked, provedStatus := .proved },
      { kind := .thm, name := `Matrix.unselected, provedStatus := .proved }]
  }]
  let source : BlockCodeData := .ofInlineBlocks blocks
  let assessment : Realizations.NodeAssessment := {
    hasNativeDeclarations := true
    hasNativeBodyRequirement := true
    hasAxiomLike := false
    nativeStatementComplete := true
    nativeBodyComplete := false
    requiredComplete := false
    statementDependenciesComplete := true
    proofDependenciesComplete := false
    details := Json.mkObj [("fixture", Json.str "MOCK: transport only; not provider success")]
  }
  let heading := codeEntryHtmlWithAssessment `matrix.siblings .theorem (some source) assessment
  let panel := panelIndicatorHtml `matrix.siblings source
  hasSubstr heading "Native body: unfinished" &&
    hasSubstr heading "Native Lean requirements: unfinished" &&
    hasSubstr panel "class=\"bp_code_decl_list\"" &&
    -- The panel shows its source snapshots' status, separately from the heading's.
    hasSubstr panel "bp_code_panel_status bp_code_link_status_proved" &&
    hasSubstr panel "<code>Matrix.checked</code>" &&
    hasSubstr panel "not realization validation"

/-- info: true -/
#guard_msgs in
#eval!
  let externalOkHtml := panelIndicatorHtml `external.ok { externalDecls := #[provedExternalRef `Ext.ok .definition] }
  let externalSorryHtml := panelIndicatorHtml `external.sorry { externalDecls := #[sorryExternalRef `Ext.sorry .theorem] }
  let externalMissingHtml := panelIndicatorHtml `external.missing { externalDecls := #[missingExternalRef `Ext.missing .definition] }
  let externalAxiomHtml := panelIndicatorHtml `external.axiom { externalDecls := #[axiomExternalRef `Ext.axiom .theorem] }
  let externalRenderFailHtml := panelIndicatorHtml `external.render_fail { externalDecls := #[renderFailedExternalRef `Ext.renderFail .theorem] }
  hasSubstr externalOkHtml "bp_code_panel_status bp_code_link_status_proved" &&
    hasSubstr externalSorryHtml "bp_code_panel_status bp_code_link_status_warning" &&
    hasSubstr externalMissingHtml "bp_code_panel_status bp_code_link_status_missing" &&
    hasSubstr externalAxiomHtml "bp_code_decl_status_axiom" &&
    !hasSubstr externalRenderFailHtml "bp_code_render_warning_badge" &&
    !hasSubstr externalRenderFailHtml "bp_render_warning_badge" &&
    hasSubstr externalRenderFailHtml "synthetic render failure"

-- A heading summarizes the union, even when literate code has its own panel.
#eval show IO Unit from do
  let source : BlockCodeData := {
    literateDeclarations := (inlineCode .proved).literateDeclarations
    externalDecls := #[sorryExternalRef `Ext.mixed .theorem] }
  let html := codeEntryHtml `mixed .theorem (some source)
  unless hasSubstr html "bp_code_link_status_warning" && hasSubstr html "Ext.mixed" &&
      source.literateDeclarations.declarations.all (fun decl => hasSubstr html decl.name.toString) do
    throw <| IO.userError "Mixed associations lost a declaration or hid its incomplete status"

-- The inline and external declaration snapshots still merge for display, but
-- their old status payload cannot complete the heading without a capture.
#eval show IO Unit from do
  let blocks := inlineCode .proved
  let declaration := blocks.declarations[0]!
  let external := missingExternalRef declaration.name
  let source : BlockCodeData := { literateDeclarations := blocks.literateDeclarations, externalDecls := #[external] }
  let summary := source.summaryLiterateDeclarations
  let inlineStatus? := summary.definedDefs[0]?.map (·.provedStatus)
  let heading := codeEntryHtml `missing.snapshot .definition (some source)
  let panel := panelIndicatorHtml `missing.snapshot source
  unless inlineStatus? == some .missing &&
      hasSubstr heading "Validation unavailable" && hasSubstr heading ">missing declaration</span>" &&
      hasSubstr panel "bp_code_panel_status bp_code_link_status_missing" do
    throw <| IO.userError "Source snapshots did not stay display-only while the captured heading stayed unavailable"

structure KindPoint where
  x : Nat

class KindShow (α : Type) where
  display : α → String

instance kindShowNat : KindShow Nat := ⟨toString⟩

theorem kindTheorem : True := trivial

def kindDefinition : Nat := 0

-- Capture names structures, classes and instances as readers do; the kernel alone
-- would call them inductive types and definitions.
/-- info: ["structure", "class", "instance", "theorem", "definition", "constructor"] -/
#guard_msgs in
#eval show Lean.MetaM (List String) from do
  let env ← Lean.getEnv
  [``KindPoint, ``KindShow, ``kindShowNat, ``kindTheorem, ``kindDefinition, ``KindPoint.mk].mapM
    fun name => do return (Data.DeclarationKind.ofConstantInfo env (← Lean.getConstInfo name)).text

end Verso.VersoBlueprintTests.BlueprintCodeRenderMatrix
