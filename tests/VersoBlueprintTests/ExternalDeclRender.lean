/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.ExternalRefSnapshot
import VersoBlueprint.Docstring.Compiled
import VersoBlueprint.Informal.ExternalCode
import VersoBlueprintTests.SorryImport.Provider

namespace Verso.VersoBlueprintTests.ExternalDeclRender

open Lean

def sameModuleRenderDef : Nat := 0

abbrev sameModuleRenderAbbrev : Nat := sameModuleRenderDef

unsafe def sameModuleRenderUnsafeDef : Nat := sameModuleRenderDef + 1

unsafe abbrev sameModuleRenderUnsafeAbbrev : Nat := sameModuleRenderUnsafeDef

theorem sameModuleRenderThm : True := by
  trivial

/--
A package-shaped structure whose constructor is intentionally much less useful
than its field list in compact external declaration panels.
-/
structure sameModuleRenderPackage where
  /-- The first value in the package. -/
  x : Nat
  /-- The second value in the package. -/
  y : Nat
  /-- The ordering witness carried by the package. -/
  hxy : x <= y
  /-- A deliberately dependent equality field. -/
  hsum : x + y = y + x

/--
# Counterexample Notes

Given a counterexample-shaped input `x + y = y + x` with $x \le y$ and

$$x + y = y + x$$

produce a package.
-/
theorem sameModuleRenderPackageExists (x y : Nat) (hxy : x <= y) :
    Nonempty sameModuleRenderPackage := by
  exact Nonempty.intro { x := x, y := y, hxy := hxy, hsum := Nat.add_comm x y }

/-- info: true -/
#guard_msgs in
#eval
  show Lean.CoreM Bool from do
    let natAdd? ← (Informal.renderDeclHtmlNodeDirect? `Nat.add).run'
    let prod? ← (Informal.renderDeclHtmlNodeDirect? `Prod).run'
    let sameDef? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderDef).run'
    let sameAbbrev? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderAbbrev).run'
    let sameUnsafeDef? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeDef).run'
    let sameUnsafeAbbrev? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeAbbrev).run'
    let sameThm? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderThm).run'
    let samePackage? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderPackage).run'
    let samePackageExists? ← (Informal.renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderPackageExists).run'
    let missing? ← (Informal.renderDeclHtmlNodeDirect? `No.Such.Declaration).run'
    let natAddHasPayload :=
      match natAdd? with
      | some html => html.render.length > 0
      | none => false
    let natAddHasLocalHover :=
      match natAdd? with
      | some html =>
        let out := html.render
        out.contains "class=\"hover-info\"" && !out.contains "data-verso-hover="
      | none => false
    let externalWrapperHtmlOk :=
      match natAdd?, sameDef?, sameAbbrev?, sameUnsafeDef?, sameUnsafeAbbrev?, sameThm? with
      | some natAdd, some sameDef, some sameAbbrev, some sameUnsafeDef, some sameUnsafeAbbrev, some sameThm =>
        let badWide := "<pre class=\"bp_external_decl_signature signature hl lean block\"><span class=\"keyword token\">def</span> <div class=\"wide-only\">"
        let badAbbrev := "<pre class=\"bp_external_decl_signature signature hl lean block\"><span class=\"keyword token\">abbrev</span> <div class=\"wide-only\">"
        let badUnsafeDef := "<pre class=\"bp_external_decl_signature signature hl lean block\"><span class=\"keyword token\">unsafe def</span> <div class=\"wide-only\">"
        let badUnsafeAbbrev := "<pre class=\"bp_external_decl_signature signature hl lean block\"><span class=\"keyword token\">unsafe abbrev</span> <div class=\"wide-only\">"
        let badTheorem := "<pre class=\"bp_external_decl_signature signature hl lean block\"><span class=\"keyword token\">theorem</span> <div class=\"wide-only\">"
        !natAdd.render.contains badWide &&
        !sameDef.render.contains badWide &&
        !sameAbbrev.render.contains badAbbrev &&
        !sameUnsafeDef.render.contains badUnsafeDef &&
        !sameUnsafeAbbrev.render.contains badUnsafeAbbrev &&
        !sameThm.render.contains badTheorem
      | _, _, _, _, _, _ => false
    let abbrevUsesAbbrevRendering :=
      match sameAbbrev? with
      | some sameAbbrev =>
        let out := sameAbbrev.render
        out.contains "sameModuleRenderAbbrev" &&
          out.contains "class=\"declaration decl def abbrev\"" &&
          out.contains "data-kind=\"abbrev\"" &&
          out.contains "<span class=\"bp_external_decl_kind\">abbrev</span>" &&
          out.contains "<span class=\"keyword token\">abbrev</span>" &&
          !out.contains "data-kind=\"def\""
      | none => false
    let unsafeDefUsesUniformDefinitionRendering :=
      match sameUnsafeDef? with
      | some sameUnsafeDef =>
        let out := sameUnsafeDef.render
        out.contains "sameModuleRenderUnsafeDef" &&
          out.contains "class=\"declaration decl def\"" &&
          out.contains "data-kind=\"def\"" &&
          out.contains "<span class=\"bp_external_decl_kind\">def</span>" &&
          out.contains "<span class=\"bp_external_decl_header_meta\">(unsafe)</span>" &&
          out.contains "<span class=\"keyword token\">unsafe def</span>"
      | none => false
    let unsafeAbbrevUsesUniformAbbrevRendering :=
      match sameUnsafeAbbrev? with
      | some sameUnsafeAbbrev =>
        let out := sameUnsafeAbbrev.render
        out.contains "sameModuleRenderUnsafeAbbrev" &&
          out.contains "class=\"declaration decl def abbrev\"" &&
          out.contains "data-kind=\"abbrev\"" &&
          out.contains "<span class=\"bp_external_decl_kind\">abbrev</span>" &&
          out.contains "<span class=\"bp_external_decl_header_meta\">(unsafe)</span>" &&
          out.contains "<span class=\"keyword token\">unsafe abbrev</span>" &&
          !out.contains "data-kind=\"unsafe abbrev\""
      | none => false
    let structureUsesFieldFirstRendering :=
      match samePackage? with
      | some samePackage =>
        let out := samePackage.render
        out.contains "class=\"declaration decl structure\"" &&
          out.contains "data-kind=\"structure\"" &&
          out.contains "<span class=\"bp_external_decl_kind\">structure</span>" &&
          out.contains "<span class=\"bp_external_decl_header_meta\">(4 fields)</span>" &&
          out.contains "sameModuleRenderPackage.x" &&
          out.contains "The first value in the package." &&
          !out.contains "sameModuleRenderPackage.mk" &&
          !out.contains "Constructor"
      | none => false
    let theoremDocstringRenderedAtBuildTime :=
      match samePackageExists? with
      | some samePackageExists =>
        let out := samePackageExists.render
        let bodyOut :=
          match out.splitOn "<div class=\"bp_external_decl_body\">" with
          | _ :: rest :: _ => rest
          | _ => ""
        let preludeMath :=
          (Informal.Docstring.rewriteMathHtml "\\newcommand{\\R}{\\mathbb{R}}" <|
            Verso.Output.Html.Markdown.toHtml "$\\R$" (math := true) (topLevel := 7)).render
        bodyOut.contains "<div class=\"docstring\">" &&
          bodyOut.contains "<p><strong>Counterexample Notes</strong></p>" &&
          !bodyOut.contains "<h1" &&
          bodyOut.contains "Given a counterexample-shaped input <code>x + y = y + x</code>" &&
          bodyOut.contains "<code class=\"bp_math inline\" data-bp-tex-prelude-id=\"default\">x \\le y</code>" &&
          bodyOut.contains "<code class=\"bp_math display\" data-bp-tex-prelude-id=\"default\">x + y = y + x</code>" &&
          !bodyOut.contains "class=\"math inline\"" &&
          !bodyOut.contains "class=\"math display\"" &&
          preludeMath.contains "class=\"bp_math inline\" data-bp-tex-prelude-id=\"default\"" &&
          preludeMath.contains "data-bp-tex-prelude=\"\\newcommand{\\R}{\\mathbb{R}}\"" &&
          bodyOut.contains "produce a package." &&
          !out.contains "<span class=\"bp_external_decl_header_meta\">(docstring)</span>"
      | none => false
    pure
      (natAddHasPayload &&
        natAddHasLocalHover &&
        externalWrapperHtmlOk &&
        abbrevUsesAbbrevRendering &&
        unsafeDefUsesUniformDefinitionRendering &&
        unsafeAbbrevUsesUniformAbbrevRendering &&
        structureUsesFieldFirstRendering &&
        theoremDocstringRenderedAtBuildTime &&
        prod?.isSome &&
        sameDef?.isSome &&
        sameAbbrev?.isSome &&
        sameUnsafeDef?.isSome &&
        sameUnsafeAbbrev?.isSome &&
        sameThm?.isSome &&
        samePackage?.isSome &&
        samePackageExists?.isSome &&
        missing?.isNone)

private def htmlTestContext :
    Verso.Doc.Html.HtmlT.Context Verso.Genre.Manual := {
  options := {
    headerLevel := 1
  }
  traverseContext := {}
  traverseState := Verso.Genre.Manual.TraverseState.initialize {}
  definitionIds := {}
  linkTargets := {}
  codeOptions := {}
}

/-- info: true -/
#guard_msgs in
#eval
  show Lean.CoreM Bool from do
    let env ← getEnv
    let some cinfo := env.find? `Nat.add
      | return false
    match ← (Informal.renderDeclHtmlDirectFromInfoE `Nat.add cinfo).run' with
    | .ok rendered =>
      pure <|
        rendered.hoverPayloads.size > 0 &&
        rendered.hoverPayloads.any (fun payload => payload.html.contains "class=\"docstring\"") &&
        rendered.html.contains "data-bp-external-hover-local=\"" &&
        rendered.html.contains "data-bp-external-hover-inline-local=\"" &&
        !rendered.html.contains "class=\"hover-info\"" &&
        rendered.selfContained.contains "class=\"hover-info\"" &&
        !rendered.selfContained.contains "data-bp-external-hover-local=" &&
        !rendered.selfContained.contains "data-bp-external-hover-inline-local="
    | .error _ => pure false

/-- info: true -/
#guard_msgs in
#eval
  let rendered : Informal.ExternalDeclRenderedHtml := {
    html :=
      "before data-bp-external-hover-local=\"1\" " ++
      "literal data-bp-external-hover-not-a-marker " ++
      "<span data-bp-external-hover-inline-local=\"2\"></span> after"
    hoverPayloads := #[]
  }
  let rewrites : Array Informal.ExternalDeclHoverRewrite := #[
    { localId := 1, attrReplacement := "data-verso-hover=\"11\"", inlineReplacement := "" },
    { localId := 2, attrReplacement := "data-verso-hover=\"12\"", inlineReplacement := "INLINE" }
  ]
  rendered.rewriteHovers rewrites ==
    "before data-verso-hover=\"11\" " ++
    "literal data-bp-external-hover-not-a-marker INLINE after"

-- A row whose docstring the block adopted as its statement carries a note in its
-- place; other rows, and blocks that adopted nothing, keep their docstrings.
/-- info: true -/
#guard_msgs in
#eval
  show Lean.CoreM Bool from do
    let opts ← Lean.getOptions
    let add ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.add)
    let mul ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.mul)
    let adopted := Informal.ExternalCode.renderPreviewHtml #[add, mul]
      (adoptedDocstring? := some `Nat.add) |>.render
    let plain := Informal.ExternalCode.renderPreviewHtml #[add, mul] |>.render
    let rows (html : String) := (html.splitOn "<li ").drop 1
    let adoptedRows := rows adopted
    pure <|
      adoptedRows.length == 2 &&
      (adoptedRows[0]!.contains "bp_external_decl_docstring_adopted" &&
        adoptedRows[0]!.contains "Its docstring is the statement above.") &&
      !(adoptedRows[1]!.contains "bp_external_decl_docstring_adopted") &&
      !plain.contains "bp_external_decl_docstring_adopted" &&
      !plain.contains "Its docstring is the statement above."

/-- info: true -/
#guard_msgs in
#eval
  show Lean.CoreM Bool from do
    let opts ← Lean.getOptions
    let ref ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.add)
    let some payloadCount :=
      (match ref.render with
      | .ok rendered =>
        if rendered.hoverPayloads.any (fun payload => payload.html.contains "class=\"docstring\"") then
          some rendered.hoverPayloads.size
        else
          none
      | .error _ => none)
      | return false
    let previewHtml := Informal.ExternalCode.renderPreviewHtml #[ref, ref] |>.render
    let (cacheHtml, cacheHoverState) :=
      Informal.ExternalCode.renderPreviewHtmlWithCacheHovers #[ref, ref] {}
    let cacheHtml := cacheHtml.render
    let renderPage (decls : Array Informal.Data.ExternalRef) :
        Verso.Doc.Html.HtmlT Verso.Genre.Manual Id Verso.Output.Html :=
      Informal.ExternalCode.renderPanelWithPageHovers
        { owner? := some "Theorem 1" }
        "Lean declarations"
        .empty
        decls
        (fun _ => none)
    let result :
        Verso.Output.Html × Verso.Code.Hover.State Verso.Output.Html :=
      Id.run <| (renderPage #[ref, ref] htmlTestContext).run {}
    let hoverState := result.snd
    let pageHtml := result.fst.render
    let failedRef : Informal.Data.ExternalRef := {
      (Informal.Data.ExternalRef.ofName `Ext.external.strategy_render_fail) with
        present := true
        kind := .theorem
        provedStatus := some .proved
        sourceHref? := some "https://example.invalid/Lean.lean#L7"
        render := .error (.exception `Ext.external.strategy_render_fail "synthetic render failure")
    }
    let expectedError :=
      "Render failed: Ext.external.strategy_render_fail: synthetic render failure"
    let previewErrorHtml :=
      Informal.ExternalCode.renderPreviewHtml #[failedRef] |>.render
    let (cacheErrorHtml, _) :=
      Informal.ExternalCode.renderPreviewHtmlWithCacheHovers #[failedRef] {}
    let cacheErrorHtml := cacheErrorHtml.render
    let (pageErrorHtml, _) :=
      Id.run <| (renderPage #[failedRef] htmlTestContext).run {}
    let pageErrorHtml := pageErrorHtml.render
    let errorFooter := "bp_external_decl_footer_status bp_external_decl_error\">render failed"
    pure <|
      payloadCount > 0 &&
      hoverState.dedup.contentId.size == payloadCount &&
      cacheHoverState.dedup.contentId.size == payloadCount &&
      pageHtml.contains "data-verso-hover=\"" &&
      cacheHtml.contains "data-verso-hover=\"" &&
      !pageHtml.contains "data-bp-external-hover-local=\"" &&
      !pageHtml.contains "data-bp-external-hover-inline-local=\"" &&
      !pageHtml.contains "class=\"hover-info\"" &&
      !pageHtml.contains "bp_external_decl_footer_status" &&
      !cacheHtml.contains "data-bp-external-hover-local=\"" &&
      !cacheHtml.contains "data-bp-external-hover-inline-local=\"" &&
      !cacheHtml.contains "class=\"hover-info\"" &&
      previewHtml.contains "class=\"hover-info\"" &&
      !previewHtml.contains "data-bp-external-hover-local=\"" &&
      !previewHtml.contains "data-bp-external-hover-inline-local=\"" &&
      #[previewErrorHtml, cacheErrorHtml, pageErrorHtml].all (fun errorHtml =>
        errorHtml.contains "bp_external_decl_render_error" && errorHtml.contains expectedError &&
          errorHtml.contains errorFooter && errorHtml.contains "https://example.invalid/Lean.lean#L7")

/-- info: true -/
#guard_msgs in
#eval
  show Lean.CoreM Bool from do
    let opts ← Lean.getOptions
    let sameDef ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderDef)
    let sameAbbrev ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderAbbrev)
    let sameUnsafeDef ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeDef)
    let sameUnsafeAbbrev ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeAbbrev)
    let importedDef ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `Nat.add)
    let importedThm ← Informal.registerExternalRefAtCurrentDir opts
      ({ (Informal.Data.ExternalRef.ofName `Nat.add_assoc) with kind := .theorem })
    let missing ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `No.Such.Declaration)
    pure <|
      sameDef.present &&
      sameDef.render.isOk &&
      sameAbbrev.present &&
      sameAbbrev.kind == .definition &&
      sameAbbrev.render.isOk &&
      sameUnsafeDef.present &&
      sameUnsafeDef.kind == .definition &&
      sameUnsafeDef.render.isOk &&
      sameUnsafeAbbrev.present &&
      sameUnsafeAbbrev.kind == .definition &&
      sameUnsafeAbbrev.render.isOk &&
      importedDef.present &&
      importedDef.render.isOk &&
      importedThm.present &&
      importedThm.render.isOk &&
      !missing.present &&
      (match missing.render with
      | .error _ => true
      | .ok _ => false)

/-- Presentation links resolve through the workspace without Lake trace inputs. -/
private def importedSourceLinkControl : CoreM Bool := do
  let workspace ← Informal.workspaceRoot
  let relative := "tests/VersoBlueprintTests/SorryImport/Provider.lean"
  let source ← IO.FS.realPath (workspace / relative)
  let reference := Informal.Data.ExternalRef.ofName `sorryImportCompleteDef
  let template := "https://source.example.invalid/{repoRelpath}#L{line}"
  let options := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate template
  let custom ← Informal.registerExternalRef options workspace reference
  let some range := custom.range? | return false
  let expected := s!"https://source.example.invalid/{relative}#L{range.pos.line}"
  return custom.provenance == .inWorkspace `VersoBlueprintTests.SorryImport.Provider source.toString &&
    custom.selectionRange?.isSome && custom.sourceHref? == some expected

/-- info: true -/
#guard_msgs in
#eval importedSourceLinkControl

end Verso.VersoBlueprintTests.ExternalDeclRender
