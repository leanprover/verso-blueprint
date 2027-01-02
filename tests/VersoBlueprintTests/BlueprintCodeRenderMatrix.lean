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

private def provedExternalRef (name : Lean.Name) (kind : Data.DeclarationKind := .defn) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      provedStatus := some .proved
      present := true
      kind
  }

private def sorryExternalRef (name : Lean.Name) (kind : Data.DeclarationKind := .thm) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := true
      kind
      provedStatus := some (.incomplete { knownSorry := #[{ location := .proof, refs? := some 1 }] })
  }

private def axiomExternalRef (name : Lean.Name) (kind : Data.DeclarationKind := .thm) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := true
      kind
      provedStatus := some .axiomLike
  }

private def missingExternalRef (name : Lean.Name) (kind : Data.DeclarationKind := .defn) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := false
      kind
  }

private def renderFailedExternalRef (name : Lean.Name) (kind : Data.DeclarationKind := .thm) : Data.ExternalRef :=
  {
    (Data.ExternalRef.ofName name) with
      present := true
      kind
      provedStatus := some .proved
      renderError? := some (.exception name "synthetic render failure")
  }

private def statementData (label : Name) (kind : Data.NodeKind) (source : Option BlockCodeData) : BlockData :=
  {
    kind := kind
    codeData := source
    label
    count := 1
  }

private def inlineCode (declStatus : Data.ProvedStatus) (kind : Data.DeclarationKind := .defn) :
    LiterateDeclarations :=
  { definedDefs := #[{ name := `Inline.status, kind, provedStatus := declStatus }] }

private def codeEntryHtml (label : Name) (kind : Data.NodeKind) (source : Option BlockCodeData) : String :=
  let data := statementData label kind source
  (CodeSummary.renderParts data { source } (fun _ => none)).codeEntry.render

private def codeEntryHtmlWithAssessment (label : Name) (kind : Data.NodeKind)
    (source : Option BlockCodeData) (assessment : Validation.NodeAssessment) : String :=
  let data := { (statementData label kind source) with assessment := some assessment }
  (CodeSummary.renderParts data { source } (fun _ => none)).codeEntry.render

private def panelIndicatorHtml (label : Name) (source : BlockCodeData) : String :=
  (CodeSummary.renderPanelIndicator label { source := some source } (fun _ => none)).indicator.render

/-- info: true -/
#guard_msgs in
#eval!
  let inlineProvedHtml := codeEntryHtml `inline.proved .definition (some { literateDeclarations := inlineCode .proved })
  let inlineSorryHtml := codeEntryHtml `inline.sorry .definition (some { literateDeclarations := inlineCode (.incomplete { knownSorry := #[{ location := .proof, refs? := some 1 }] }) })
  let axiomCode := inlineCode .axiomLike .axiom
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
  let source : BlockCodeData := {
    literateDeclarations := {
      definedTheorems := #[
        { kind := .thm, name := `Matrix.checked, provedStatus := .proved },
        { kind := .thm, name := `Matrix.unselected, provedStatus := .proved }]
    }
  }
  let assessment : Validation.NodeAssessment := {
    statement := some .complete
    proof := some .unfinished
  }
  let heading := codeEntryHtmlWithAssessment `matrix.siblings .theorem (some source) assessment
  let panel := panelIndicatorHtml `matrix.siblings source
  hasSubstr heading "Proof: unfinished" &&
    hasSubstr heading "Native Lean requirements: unfinished" &&
    hasSubstr panel "class=\"bp_code_decl_list\"" &&
    -- The panel shows its source snapshots' status, separately from the heading's.
    hasSubstr panel "bp_code_panel_status bp_code_link_status_proved" &&
    hasSubstr panel "<code>Matrix.checked</code>" &&
    hasSubstr panel "not realization validation"

/-- info: true -/
#guard_msgs in
#eval!
  let externalOkHtml := panelIndicatorHtml `external.ok { externalDecls := #[provedExternalRef `Ext.ok .defn] }
  let externalSorryHtml := panelIndicatorHtml `external.sorry { externalDecls := #[sorryExternalRef `Ext.sorry .thm] }
  let externalMissingHtml := panelIndicatorHtml `external.missing { externalDecls := #[missingExternalRef `Ext.missing .defn] }
  let externalAxiomHtml := panelIndicatorHtml `external.axiom { externalDecls := #[axiomExternalRef `Ext.axiom .thm] }
  let externalRenderFailHtml := panelIndicatorHtml `external.render_fail { externalDecls := #[renderFailedExternalRef `Ext.renderFail .thm] }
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
    literateDeclarations := inlineCode .proved
    externalDecls := #[sorryExternalRef `Ext.mixed .thm] }
  let html := codeEntryHtml `mixed .theorem (some source)
  unless hasSubstr html "bp_code_link_status_warning" && hasSubstr html "Ext.mixed" &&
      source.literateDeclarations.declarations.all (fun decl => hasSubstr html decl.name.toString) do
    throw <| IO.userError "Mixed associations lost a declaration or hid its incomplete status"

-- The inline and external declaration snapshots still merge for display, but
-- their old status payload cannot complete the heading without a capture.
#eval show IO Unit from do
  let decls := inlineCode .proved
  let declaration := decls.declarations[0]!
  let external := missingExternalRef declaration.name
  let source : BlockCodeData := { literateDeclarations := decls, externalDecls := #[external] }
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

-- Code panel summaries link declaration names to source when `hrefOf` resolves them,
-- keeping the links outside the status popup trigger button (valid HTML5) and leaving
-- unresolved declarations as plain `<code>` elements.
#eval show IO Unit from do
  let hrefOf : Name → Option String
    | `Ext.linked => some "https://example.org/Ext.lean#L10-L20"
    | _ => none
  let source : BlockCodeData := {
    externalDecls := #[
      provedExternalRef `Ext.linked .thm,
      provedExternalRef `Ext.unlinked .defn
    ]
  }
  let html := (CodeSummary.renderPanelIndicator `panel.links { source := some source } hrefOf).indicator.render
  unless hasSubstr html
      "<span class=\"bp_code_panel_decls\"><a class=\"bp_code_panel_decl_link\" href=\"https://example.org/Ext.lean#L10-L20\"><code>Ext.linked</code></a>, <code>Ext.unlinked</code></span>" do
    throw <| IO.userError s!"Expected linked and unlinked declaration names in panel summary; got:\n{html}"
  unless appearsBefore html "bp_code_panel_decl_link" "<button " do
    throw <| IO.userError s!"Declaration link must sit outside the status popup trigger button; got:\n{html}"

end Verso.VersoBlueprintTests.BlueprintCodeRenderMatrix
