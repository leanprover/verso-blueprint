/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.DeclSnippet
import VersoBlueprint.DeclSnippet.Render
import VersoBlueprint.ExternalRefSnapshot
import VersoBlueprint.Docstring.Compiled
import VersoBlueprint.Informal.ExternalCode.Render
import VersoBlueprint.Source.Data
import VersoBlueprintTests.SorryImport.Provider

namespace Verso.VersoBlueprintTests.ExternalDeclRender

open Lean

private def renderDeclHtmlNodeDirect? (decl : Name) : MetaM (Option Informal.ExternalDeclHtml) := do
  let decl := decl.eraseMacroScopes
  try
    let env ← getEnv
    let some cinfo := env.find? decl
      | return none
    match ← Informal.DeclSnippet.captureDeclPayload decl cinfo with
    | .ok payload =>
      return some (Informal.DeclSnippet.renderDeclSnippetSelfContained payload.exports payload.snippet)
    | .error err =>
      logError m!"External declaration rendering failed for {decl}: {err.message}"
      return none
  catch ex =>
    logError m!"External declaration rendering failed for {decl}: {← ex.toMessageData.toString}"
    return none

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
    let natAdd? ← (renderDeclHtmlNodeDirect? `Nat.add).run'
    let prod? ← (renderDeclHtmlNodeDirect? `Prod).run'
    let sameDef? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderDef).run'
    let sameAbbrev? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderAbbrev).run'
    let sameUnsafeDef? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeDef).run'
    let sameUnsafeAbbrev? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeAbbrev).run'
    let sameThm? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderThm).run'
    let samePackage? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderPackage).run'
    let samePackageExists? ← (renderDeclHtmlNodeDirect? `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderPackageExists).run'
    let missing? ← (renderDeclHtmlNodeDirect? `No.Such.Declaration).run'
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
          !out.contains "bp_external_decl_kicker" &&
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
          !out.contains "bp_external_decl_kicker" &&
          out.contains "<span class=\"keyword token\">unsafe def</span>"
      | none => false
    let unsafeAbbrevUsesUniformAbbrevRendering :=
      match sameUnsafeAbbrev? with
      | some sameUnsafeAbbrev =>
        let out := sameUnsafeAbbrev.render
        out.contains "sameModuleRenderUnsafeAbbrev" &&
          out.contains "class=\"declaration decl def abbrev\"" &&
          out.contains "data-kind=\"abbrev\"" &&
          out.contains "<span class=\"keyword token\">unsafe abbrev</span>" &&
          !out.contains "data-kind=\"unsafe abbrev\""
      | none => false
    let structureUsesFieldFirstRendering :=
      match samePackage? with
      | some samePackage =>
        let out := samePackage.render
        out.contains "class=\"declaration decl structure\"" &&
          out.contains "data-kind=\"structure\"" &&
          !out.contains "bp_external_decl_header_meta" &&
          out.contains "<span class=\"keyword token\">structure</span>" &&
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
        bodyOut.contains "<div class=\"docstring\">" &&
          bodyOut.contains "<p><strong>Counterexample Notes</strong></p>" &&
          !bodyOut.contains "<h1" &&
          bodyOut.contains "Given a counterexample-shaped input <code>x + y = y + x</code>" &&
          bodyOut.contains "<code class=\"bp_math inline\" data-bp-tex-prelude-id=\"default\">x \\le y</code>" &&
          bodyOut.contains "<code class=\"bp_math display\" data-bp-tex-prelude-id=\"default\">x + y = y + x</code>" &&
          !bodyOut.contains "class=\"math inline\"" &&
          !bodyOut.contains "class=\"math display\"" &&
          bodyOut.contains "produce a package." &&
          !out.contains "bp_external_decl_header_meta"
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
    match ← (Informal.DeclSnippet.captureDeclPayload `Nat.add cinfo).run' with
    | .ok payload =>
      let (withHovers, hoverState) :=
        (Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers
          (m := StateM (Verso.Code.Hover.State Verso.Output.Html))
          payload.exports payload.snippet).run {}
      let pageHtml := withHovers.render
      let selfContained :=
        (Informal.DeclSnippet.renderDeclSnippetSelfContained payload.exports payload.snippet).render
      pure <|
        hoverState.dedup.contentId.size > 0 &&
        pageHtml.contains "data-verso-hover=\"" &&
        !pageHtml.contains "data-bp-external-hover-local=" &&
        !pageHtml.contains "data-bp-external-hover-inline-local=" &&
        !pageHtml.contains "class=\"hover-info\"" &&
        selfContained.contains "class=\"hover-info\"" &&
        !selfContained.contains "data-verso-hover=" &&
        !selfContained.contains "data-bp-external-hover-local=" &&
        !selfContained.contains "data-bp-external-hover-inline-local="
    | .error _ => pure false

-- A row whose docstring the block adopted as its statement carries a note in its
-- place; other rows, and blocks that adopted nothing, keep their docstrings.
/-- info: true -/
#guard_msgs in
#eval
  show Lean.CoreM Bool from do
    let opts ← Lean.getOptions
    let add ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.add)
    let mul ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.mul)
    let lookupSnippet := Informal.externalDeclSnippetPairLookup? (← Lean.getEnv)
    let adopted := Informal.ExternalCode.renderPreviewHtml #[add, mul] lookupSnippet
      (adoptedDocstring? := some `Nat.add) |>.render
    let plain := Informal.ExternalCode.renderPreviewHtml #[add, mul] lookupSnippet |>.render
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
    let lookupSnippet := Informal.externalDeclSnippetPairLookup? (← Lean.getEnv)
    let some (exports, snippet) := lookupSnippet ref.canonical
      | return false
    let (_, singleHoverState) :=
      (Informal.DeclSnippet.renderDeclSnippetHtmlWithHovers
        (m := StateM (Verso.Code.Hover.State Verso.Output.Html))
        exports snippet).run {}
    let payloadCount := singleHoverState.dedup.contentId.size
    let previewHtml := Informal.ExternalCode.renderPreviewHtml #[ref, ref] lookupSnippet |>.render
    let (graftHtml, graftHoverState) :=
      Informal.ExternalCode.renderPreviewHtmlWithHovers #[ref, ref] {} lookupSnippet
    let graftHtml := graftHtml.render
    let renderPage (decls : Array Informal.Data.ExternalRef) :
        Verso.Doc.Html.HtmlT Verso.Genre.Manual Id Verso.Output.Html :=
      Informal.ExternalCode.renderPanelWithPageHovers
        { owner? := some "Theorem 1" }
        "Lean declarations"
        .empty
        decls
        lookupSnippet
        (fun _ => none)
    let result :
        Verso.Output.Html × Verso.Code.Hover.State Verso.Output.Html :=
      Id.run <| (renderPage #[ref, ref] htmlTestContext).run {}
    let hoverState := result.snd
    let pageHtml := result.fst.render
    let failedRef : Informal.Data.ExternalRef := {
      (Informal.Data.ExternalRef.ofName `Ext.external.strategy_render_fail) with
        present := true
        kind := .thm
        provedStatus := some .proved
        sourceHref? := some "https://example.invalid/Lean.lean#L7"
        renderError? := some (.exception `Ext.external.strategy_render_fail "synthetic render failure")
    }
    let expectedError :=
      "Render failed: Ext.external.strategy_render_fail: synthetic render failure"
    let previewErrorHtml :=
      Informal.ExternalCode.renderPreviewHtml #[failedRef] lookupSnippet |>.render
    let (graftErrorHtml, _) :=
      Informal.ExternalCode.renderPreviewHtmlWithHovers #[failedRef] {} lookupSnippet
    let graftErrorHtml := graftErrorHtml.render
    let (pageErrorHtml, _) :=
      Id.run <| (renderPage #[failedRef] htmlTestContext).run {}
    let pageErrorHtml := pageErrorHtml.render
    let errorFooter := "bp_external_decl_footer_status bp_external_decl_error\">render failed"
    pure <|
      payloadCount > 0 &&
      hoverState.dedup.contentId.size == payloadCount &&
      graftHoverState.dedup.contentId.size == payloadCount &&
      #[pageHtml, graftHtml].all (fun html =>
        html.contains "data-verso-hover=\"" &&
        !html.contains "data-bp-external-hover-local=\"" &&
        !html.contains "data-bp-external-hover-inline-local=\"" &&
        !html.contains "class=\"hover-info\"") &&
      !pageHtml.contains "bp_external_decl_footer_status" &&
      previewHtml.contains "class=\"hover-info\"" &&
      !previewHtml.contains "data-bp-external-hover-local=\"" &&
      !previewHtml.contains "data-bp-external-hover-inline-local=\"" &&
      #[previewErrorHtml, graftErrorHtml, pageErrorHtml].all (fun errorHtml =>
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
      (Informal.Data.ExternalRef.ofName `Nat.add_assoc)
    let missing ← Informal.registerExternalRefAtCurrentDir opts
      (Informal.Data.ExternalRef.ofName `No.Such.Declaration)
    let envAfter ← Lean.getEnv
    let hasStored (ref : Informal.Data.ExternalRef) : Bool :=
      ref.renderError?.isNone && (Informal.externalDeclSnippetLookup? envAfter ref.canonical).isSome
    pure <|
      sameDef.present &&
      hasStored sameDef &&
      sameAbbrev.present &&
      sameAbbrev.kind == .defn &&
      hasStored sameAbbrev &&
      sameUnsafeDef.present &&
      sameUnsafeDef.kind == .defn &&
      hasStored sameUnsafeDef &&
      sameUnsafeAbbrev.present &&
      sameUnsafeAbbrev.kind == .defn &&
      hasStored sameUnsafeAbbrev &&
      importedDef.present &&
      hasStored importedDef &&
      importedThm.present &&
      hasStored importedThm &&
      !missing.present &&
      missing.renderError?.isSome

-- Each call observes a new workspace state. Session reuse is tested separately below.
private def refreshOnce (opts : Options) (root : System.FilePath)
    (ref : Informal.Data.ExternalRef) : CoreM Informal.Data.ExternalRef := do
  let refresh ← Informal.makeExternalRefRefresher opts root
  liftM <| refresh ref

/-- Presentation links resolve through the workspace without Lake trace inputs. -/
private def importedSourceLinkControl : CoreM Bool := do
  let workspace ← Informal.workspaceRoot
  let relative := "tests/VersoBlueprintTests/SorryImport/Provider.lean"
  let reference := Informal.Data.ExternalRef.ofName `sorryImportCompleteDef
  let template := "https://source.example.invalid/{repoRelpath}#L{line}"
  let options := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate template
  let custom ← Informal.registerExternalRef options workspace reference
  let some range := custom.range? | return false
  let expected := s!"https://source.example.invalid/{relative}#L{range.start.line + 1}"
  let fullTemplate := "https://source.example.invalid/{repoRelpath}#L{line}:{column}-L{endLine}:{endColumn}"
  let fullOptions := options.set `verso.blueprint.externalCode.sourceLinkTemplate fullTemplate
  -- Check template formatting at a supplied range independently of live range lookup.
  let link ← Informal.sourceLinkHref? fullOptions workspace custom.provenance.moduleName?
    (some (workspace / relative)) (some ⟨⟨1, 3⟩, ⟨4, 7⟩⟩)
  return link == some s!"https://source.example.invalid/{relative}#L2:3-L5:7" &&
    custom.provenance == .inWorkspace `VersoBlueprintTests.SorryImport.Provider relative &&
    custom.selectionRange?.isSome && custom.sourceHref? == some expected

/-- info: true -/
#guard_msgs in
#eval importedSourceLinkControl

/-- Regression test for `Main.lean` source-path shadowing when `LEAN_SRC_PATH`
lists a transitive dependency (e.g. `.lake/packages/MD4Lean/Main.lean`) ahead of
the owning package's `src/Main.lean`. Covers materialized `.olean` anchoring,
omitted owning `srcDir`, cache-in-place `selectionRange` disambiguation (with
Unicode prefix), stale `.olean` rescue, root-vs-`.lake/packages` exclusion, and
refusal to fabricate a path on true ambiguity. -/
private def shadowedMainSourceResolutionTest : CoreM Bool := do
  -- Exercise the same owner lookup used for declaration and widget sources.
  let lakeOlean : System.FilePath :=
    "/tmp/ws/riemann-hypothesis/.lake/build/lib/lean/Main.olean"
  let hyphenOlean : System.FilePath :=
    "/tmp/pkg/.lake/build/lib/lean/foo-bar.olean"
  let stdOlean : System.FilePath :=
    "/tmp/toolchain/lib/lean/Init/Prelude.olean"
  let cacheOlean : System.FilePath :=
    "/tmp/ws/.worktrees/_lake-artifact-cache/v4.37.0-rc1/deadbeef.olean"
  let owner := VersoBlueprint.LakeWorkspace.resolveOwnerFromOLean? []
  unless (← owner lakeOlean `Main) == some (some (System.FilePath.mk "/tmp/ws/riemann-hypothesis")) &&
      (← owner hyphenOlean (Lean.Name.mkSimple "foo-bar")) == some (some (System.FilePath.mk "/tmp/pkg")) &&
      (← owner stdOlean `Init.Prelude) == some (some (System.FilePath.mk "/tmp/toolchain")) &&
      (← owner cacheOlean `Main).isNone do
    return false
  let pid ← IO.Process.getPID
  let root : System.FilePath := s!"/tmp/vbp-shadow-main-test-{pid}"
  let md4Dir := root / ".lake" / "packages" / "MD4Lean"
  let md4OleanDir := md4Dir / ".lake" / "build" / "lib" / "lean"
  let otherDir := root / ".lake" / "packages" / "OtherPkg"
  let grhRoot := root / "riemann-hypothesis"
  let grhSrcDir := grhRoot / "src"
  let grhOleanDir := grhRoot / ".lake" / "build" / "lib" / "lean"
  let rootOleanDir := root / ".lake" / "build" / "lib" / "lean"
  let subRoot := root / "multi-demo"
  let demoA := subRoot / "demo"
  let demoB := subRoot / "demo-toml"
  try
    IO.FS.createDirAll md4OleanDir
    IO.FS.createDirAll otherDir
    IO.FS.createDirAll grhSrcDir
    IO.FS.createDirAll grhOleanDir
    IO.FS.createDirAll rootOleanDir
    IO.FS.createDirAll demoA
    IO.FS.createDirAll demoB
    let md4Main := md4Dir / "Main.lean"
    let otherMain := otherDir / "Main.lean"
    let grhMain := grhSrcDir / "Main.lean"
    let rootMain := root / "Main.lean"
    let demoAMain := demoA / "Main.lean"
    let demoBMain := demoB / "Main.lean"
    IO.FS.writeFile md4Main "import MD4Lean\ndef main : IO Unit := pure ()\n"
    IO.FS.writeFile otherMain "def otherEntry : Nat := 2\n"
    IO.FS.writeFile grhMain <|
      "-- comment\n/- α😀 -/ theorem riemannHypothesis : True := trivial\n" ++
      "instance : Inhabited Unit := ⟨()⟩\n" ++
      "def Nat.add : Nat := 0\n" ++
      "def _root_.rootOnly : Nat := 0\n" ++
      "def «_root_».quotedRoot : Nat := 0\n"
    let oldPkgDir := root / "old-wt"
    let oldSrcDir := oldPkgDir / "src"
    let oldOleanDir := oldPkgDir / ".lake" / "build" / "lib" / "lean"
    let newSrcDir := root / "new-wt" / "src"
    IO.FS.createDirAll oldSrcDir
    IO.FS.createDirAll oldOleanDir
    IO.FS.createDirAll newSrcDir
    let oldWtMain := oldSrcDir / "Main.lean"
    let oldWtOlean := oldOleanDir / "Main.olean"
    let newWtMain := newSrcDir / "Main.lean"
    IO.FS.writeFile oldWtMain "def sharedDecl : Nat := 0\n"
    IO.FS.writeFile oldWtOlean ""
    IO.FS.writeFile newWtMain "def sharedDecl : Nat := 0\ndef onlyInNew : Nat := 1\n"
    IO.FS.writeFile rootMain "def rootEntry : Nat := 1\n"
    IO.FS.writeFile demoAMain "def demoA : Nat := 1\n"
    IO.FS.writeFile demoBMain "def demoB : Nat := 2\n"
    let grhOlean := grhOleanDir / "Main.olean"
    let md4Olean := md4OleanDir / "Main.olean"
    let rootOlean := rootOleanDir / "Main.olean"
    IO.FS.writeFile grhOlean ""
    IO.FS.writeFile md4Olean ""
    IO.FS.writeFile rootOlean ""
    let realRoot ← IO.FS.realPath root
    let realSubRoot ← IO.FS.realPath subRoot
    let realGrhMain ← IO.FS.realPath grhMain
    let realRootMain ← IO.FS.realPath rootMain
    let realDemoBMain ← IO.FS.realPath demoBMain
    let realOldWtMain ← IO.FS.realPath oldWtMain
    let realNewWtMain ← IO.FS.realPath newWtMain
    let sp : Lean.SearchPath := [md4Dir, grhSrcDir]
    -- 1. Materialized `.olean` anchors to `riemann-hypothesis/src/Main.lean` even without `selectionRange`.
    let (res1, cache1) ←
      Informal.resolveModuleSourcePath? realRoot sp (some grhOlean) `Main
    -- 2. Even if `grhSrcDir` is omitted from `LEAN_SRC_PATH`, `.olean` anchoring finds `src/Main.lean`.
    let (res2, cache2) ←
      Informal.resolveModuleSourcePath? realRoot [md4Dir] (some grhOlean) `Main
    -- 3. Cache-in-place (`oleanPath? = none`): `selectionRange` on Unicode-prefixed line disambiguates cleanly.
    let selRange : Lean.Lsp.Range := ⟨⟨1, 18⟩, ⟨1, 35⟩⟩
    let (res3, cache3) ←
      Informal.resolveModuleSourcePath? realRoot sp none `Main (some `riemannHypothesis) (some selRange)
    -- 4. Stale wrong `.olean` (pointing at MD4Lean) is rescued by `selectionRange` when true file is present.
    let (res4, cache4) ←
      Informal.resolveModuleSourcePath? realRoot sp (some md4Olean) `Main (some `riemannHypothesis) (some selRange)
    -- 5. True ambiguity (`oleanPath? = none`, no `selectionRange`) returns `(none, false)` without fabricating `MD4Lean/Main.lean`.
    let (res5, cache5) ←
      Informal.resolveModuleSourcePath? realRoot sp none `Main
    -- 6. Root package `.olean` excludes `<root>/.lake/packages/MD4Lean/Main.lean` and selects `<root>/Main.lean`.
    let (res6, cache6) ←
      Informal.resolveModuleSourcePath? realRoot [md4Dir, root] (some rootOlean) `Main
    -- 7. Sole unanchored search-path hit MUST still pass `selectionRange` verification (never cache MD4Lean for `riemannHypothesis`).
    let (res7, cache7) ←
      Informal.resolveModuleSourcePath? realRoot [md4Dir] none `Main (some `riemannHypothesis) (some selRange)
    -- 8. Stale `.olean` hint MUST NOT override a failed `selectionRange` check when no candidate matches.
    let (res8, cache8) ←
      Informal.resolveModuleSourcePath? realRoot [md4Dir, otherDir] (some md4Olean) `Main (some `riemannHypothesis) (some selRange)
    -- 9. Workspace fallback with multiple subdirectories (`demo/Main.lean` + `demo-toml/Main.lean`):
    --    ambiguous without range -> `(none, false)`; disambiguated with range -> `demo-toml/Main.lean`.
    let (res9a, cache9a) ←
      Informal.resolveModuleSourcePath? realSubRoot [] none `Main
    let demoBSel : Lean.Lsp.Range := ⟨⟨0, 4⟩, ⟨0, 9⟩⟩
    let (res9b, cache9b) ←
      Informal.resolveModuleSourcePath? realSubRoot [] none `Main (some `demoB) (some demoBSel)
    -- 10. Partial identifier prefix (`riemann` covering first 7 chars of `riemannHypothesis`)
    --     MUST NOT verify or cache `src/Main.lean`.
    let prefixSel : Lean.Lsp.Range := ⟨⟨1, 18⟩, ⟨1, 25⟩⟩
    let (res10, cache10) ←
      Informal.resolveModuleSourcePath? realRoot sp none `Main (some `riemann) (some prefixSel)
    -- 11. Uncorroborated `instance` keyword without `.olean` anchor or corroborating
    --     `exactName` evidence MUST return `(none, false)`.
    let instSel : Lean.Lsp.Range := ⟨⟨2, 0⟩, ⟨2, 8⟩⟩
    let badExtra : Lean.Lsp.Range := ⟨⟨0, 0⟩, ⟨0, 5⟩⟩
    let (res11, cache11) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `unrelatedInst) (some instSel) #[(`nonexistentDecl, badExtra)]
    -- 12. Columns past the end of line 1 (`-- comment` = 10 chars) wrapping onto line 2
    --     MUST NOT verify `riemannHypothesis` on line 2.
    let overflowSel : Lean.Lsp.Range := ⟨⟨0, 29⟩, ⟨0, 46⟩⟩
    let (res12, cache12) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `riemannHypothesis) (some overflowSel)
    -- 13. Conflicting qualified name (`Int.add` against written `Nat.add` on line 4)
    --     MUST NOT match as an exact name; matching `Nat.add` MUST succeed.
    let natAddSel : Lean.Lsp.Range := ⟨⟨3, 4⟩, ⟨3, 11⟩⟩
    let (res13a, cache13a) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `Int.add) (some natAddSel)
    let (res13b, cache13b) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `Nat.add) (some natAddSel)
    -- 14. Unquoted leading `_root_.` is an absolute qualifier matching only the
    --     full canonical name, while quoted `«_root_»` is a literal namespace.
    let rootOnlySel : Lean.Lsp.Range := ⟨⟨4, 4⟩, ⟨4, 19⟩⟩
    let quotedRootSel : Lean.Lsp.Range := ⟨⟨5, 4⟩, ⟨5, 23⟩⟩
    let (res14a, cache14a) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `rootOnly) (some rootOnlySel)
    let (res14b, cache14b) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `NS.rootOnly) (some rootOnlySel)
    let (res14c, cache14c) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `quotedRoot) (some quotedRootSel)
    let (res14d, cache14d) ←
      Informal.resolveModuleSourcePath? realRoot [grhSrcDir] none `Main
        (some `«_root_».quotedRoot) (some quotedRootSel)
    -- 15. A search-path tie-break (`sharedDecl` in both `old-wt` and `new-wt`)
    --     must stay provisional (not cached), and even a pre-cached `old-wt`
    --     path must be rechecked and rejected when `onlyInNew` is looked up next.
    let sharedSel : Lean.Lsp.Range := ⟨⟨0, 4⟩, ⟨0, 14⟩⟩
    let onlyNewSel : Lean.Lsp.Range := ⟨⟨1, 4⟩, ⟨1, 13⟩⟩
    let (res15Tie, cache15Tie) ←
      Informal.resolveModuleSourcePath? realRoot [oldSrcDir, newSrcDir] (some oldWtOlean) `Main
        (some `sharedDecl) (some sharedSel)
    Informal.RuntimeCache.clear
    let res15a ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldSrcDir, newSrcDir] (some oldWtOlean) `Main
        `sharedDecl (some sharedSel)
    let res15b ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldSrcDir, newSrcDir] (some oldWtOlean) `Main
        `onlyInNew (some onlyNewSel)
    -- Also verify explicit stale-cache invalidation when `oldWtMain` was cached.
    Informal.RuntimeCache.storeModuleSourcePath realRoot `Main realOldWtMain
    let res15c ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldSrcDir, newSrcDir] (some oldWtOlean) `Main
        `onlyInNew (some onlyNewSel)
    -- 16. When extra declaration evidence (`onlyInNew`) distinguishes `new-wt` from
    --     `old-wt`, even the FIRST lookup of `sharedDecl` must select `new-wt`
    --     over `old-wt`'s stale `.olean` tie-break (both cold and with stale cache).
    let (res16a, cache16a) ←
      Informal.resolveModuleSourcePath? realRoot [oldSrcDir, newSrcDir] (some oldWtOlean) `Main
        (some `sharedDecl) (some sharedSel) #[(`onlyInNew, onlyNewSel)]
    Informal.RuntimeCache.storeModuleSourcePath realRoot `Main realOldWtMain
    let res16b ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldSrcDir, newSrcDir] (some oldWtOlean) `Main
        `sharedDecl (some sharedSel) #[(`onlyInNew, onlyNewSel)]
    -- 17. A warm cache populated by a genuine exact declaration (`Nat.add`) MUST NOT
    --     bypass the uncorroborated `instance` keyword safeguard on a later query.
    Informal.RuntimeCache.clear
    let res17Warm ←
      Informal.resolveCachedModuleSourcePath? realRoot [grhSrcDir] none `Main
        `Nat.add (some natAddSel)
    let res17Inst ←
      Informal.resolveCachedModuleSourcePath? realRoot [grhSrcDir] none `Main
        `unrelatedInst (some instSel) #[(`nonexistentDecl, badExtra)]
    -- 18. A cached path with weak (`ownerName`) extra evidence MUST NOT bypass
    --     cold ranking when another candidate has an exact match for that extra
    --     declaration (e.g. `Group` in `old-wt` vs `value` in `new-wt` for
    --     `Group.value` on line 2/3 — use line 2 aligned to col 10..15).
    let oldWeakDir := root / "old-weak" / "src"
    let oldWeakOleanDir := root / "old-weak" / ".lake" / "build" / "lib" / "lean"
    let newExactDir := root / "new-exact" / "src"
    IO.FS.createDirAll oldWeakDir
    IO.FS.createDirAll oldWeakOleanDir
    IO.FS.createDirAll newExactDir
    let oldWeakMain := oldWeakDir / "Main.lean"
    let oldWeakOlean := oldWeakOleanDir / "Main.olean"
    let newExactMain := newExactDir / "Main.lean"
    IO.FS.writeFile oldWeakMain "def shared : Nat := 0\ninductive Group | mk\n"
    IO.FS.writeFile oldWeakOlean ""
    IO.FS.writeFile newExactMain "def shared : Nat := 0\ndef       value : Nat := 1\n"
    let realNewExactMain ← IO.FS.realPath newExactMain
    let shared18Sel : Lean.Lsp.Range := ⟨⟨0, 4⟩, ⟨0, 10⟩⟩
    let groupValSel : Lean.Lsp.Range := ⟨⟨1, 10⟩, ⟨1, 15⟩⟩
    -- Cold lookup selects `new-exact/Main.lean` (2 exact vs 1 exact + 1 owner).
    let (res18Cold, cache18Cold) ←
      Informal.resolveModuleSourcePath? realRoot [oldWeakDir, newExactDir] (some oldWeakOlean) `Main
        (some `shared) (some shared18Sel) #[(`Group.value, groupValSel)]
    -- Range-less lookup caches `old-weak/Main.lean` via `.olean`, then the exact
    -- same query must still route through cold ranking and select `new-exact/Main.lean`.
    Informal.RuntimeCache.clear
    let _ ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldWeakDir, newExactDir] (some oldWeakOlean) `Main
        `shared none
    let res18Warm ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldWeakDir, newExactDir] (some oldWeakOlean) `Main
        `shared (some shared18Sel) #[(`Group.value, groupValSel)]
    -- Equal max-score tie (`shared` + `witness` at identical ranges in both
    -- `old-tie` and `new-tie`): even with a stale `old-tie` cache entry, the
    -- anchored lookup must select `new-tie` and the unanchored lookup must
    -- return `none`, matching cold behavior.
    let oldTieDir := root / "old-tie" / "src"
    let newTieDir := root / "new-tie" / "src"
    let newTieOleanDir := root / "new-tie" / ".lake" / "build" / "lib" / "lean"
    IO.FS.createDirAll oldTieDir
    IO.FS.createDirAll newTieDir
    IO.FS.createDirAll newTieOleanDir
    let oldTieMain := oldTieDir / "Main.lean"
    let newTieMain := newTieDir / "Main.lean"
    let newTieOlean := newTieOleanDir / "Main.olean"
    IO.FS.writeFile oldTieMain "def shared : Nat := 0\ndef witness : Nat := 1\n"
    IO.FS.writeFile newTieMain "def shared : Nat := 10\ndef witness : Nat := 20\n"
    IO.FS.writeFile newTieOlean ""
    let realOldTieMain ← IO.FS.realPath oldTieMain
    let realNewTieMain ← IO.FS.realPath newTieMain
    let witnessSel : Lean.Lsp.Range := ⟨⟨1, 4⟩, ⟨1, 11⟩⟩
    Informal.RuntimeCache.storeModuleSourcePath realRoot `Main realOldTieMain
    let res18TieAnchored ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldTieDir, newTieDir] (some newTieOlean) `Main
        `shared (some shared18Sel) #[(`witness, witnessSel)]
    Informal.RuntimeCache.storeModuleSourcePath realRoot `Main realOldTieMain
    let res18TieUnanchored ←
      Informal.resolveCachedModuleSourcePath? realRoot [oldTieDir, newTieDir] none `Main
        `shared (some shared18Sel) #[(`witness, witnessSel)]
    -- 19. A nested Lake dependency (`pkg/examples/demo/.lake/packages/Other/Main.lean`)
    --     MUST NOT count as a direct source of `pkg` (even when it is the only
    --     search-path entry or tied with `pkg/src/Main.lean`), while a dependency's
    --     own `.olean` still anchors its own sources.
    let nestedPkg := root / "nested-pkg"
    let nestedPkgSrc := nestedPkg / "src"
    let nestedPkgOleanDir := nestedPkg / ".lake" / "build" / "lib" / "lean"
    let nestedDep := nestedPkg / "examples" / "demo" / ".lake" / "packages" / "Other"
    let nestedDepOleanDir := nestedDep / ".lake" / "build" / "lib" / "lean"
    IO.FS.createDirAll nestedPkgSrc
    IO.FS.createDirAll nestedPkgOleanDir
    IO.FS.createDirAll nestedDep
    IO.FS.createDirAll nestedDepOleanDir
    let nestedPkgMain := nestedPkgSrc / "Main.lean"
    let nestedPkgOlean := nestedPkgOleanDir / "Main.olean"
    let nestedDepMain := nestedDep / "Main.lean"
    let nestedDepOlean := nestedDepOleanDir / "Main.olean"
    IO.FS.writeFile nestedPkgMain "def shared : Nat := 0\n"
    IO.FS.writeFile nestedPkgOlean ""
    IO.FS.writeFile nestedDepMain "def shared : Nat := 1\n"
    IO.FS.writeFile nestedDepOlean ""
    let realNestedPkgMain ← IO.FS.realPath nestedPkgMain
    let realNestedDepMain ← IO.FS.realPath nestedDepMain
    let (res19a, cache19a) ←
      Informal.resolveModuleSourcePath? realRoot [nestedDep] (some nestedPkgOlean) `Main
        (some `shared) (some shared18Sel)
    let (res19b, cache19b) ←
      Informal.resolveModuleSourcePath? realRoot [nestedDep, nestedPkgSrc] (some nestedPkgOlean) `Main
        (some `shared) (some shared18Sel)
    let (res19c, _) ←
      Informal.resolveModuleSourcePath? realRoot [nestedDep, nestedPkgSrc] (some nestedDepOlean) `Main
        (some `shared) (some shared18Sel)
    -- 20. A miss with an empty search path MUST NOT poison the cache when
    --     `src/Main.lean` is later created in the workspace.
    let lateWs := root / "late-ws"
    IO.FS.createDirAll (lateWs / "src")
    let realLateWs ← IO.FS.realPath lateWs
    Informal.RuntimeCache.clear
    let res20Miss ←
      Informal.resolveCachedModuleSourcePath? realLateWs [] none `Main
        `shared (some shared18Sel)
    let lateMain := lateWs / "src" / "Main.lean"
    IO.FS.writeFile lateMain "def shared : Nat := 0\n"
    let realLateMain ← IO.FS.realPath lateMain
    let res20Found ←
      Informal.resolveCachedModuleSourcePath? realLateWs [] none `Main
        `shared (some shared18Sel)
    return res1 == some realGrhMain && !cache1 &&
      res2 == some realGrhMain && !cache2 &&
      res3 == some realGrhMain && cache3 &&
      res4 == some realGrhMain && cache4 &&
      res5.isNone && !cache5 &&
      res6 == some realRootMain && !cache6 &&
      res7.isNone && !cache7 &&
      res8.isNone && !cache8 &&
      res9a.isNone && !cache9a &&
      res9b == some realDemoBMain && cache9b &&
      res10.isNone && !cache10 &&
      res11.isNone && !cache11 &&
      res12.isNone && !cache12 &&
      res13a.isNone && !cache13a &&
      res13b == some realGrhMain && cache13b &&
      res14a == some realGrhMain && cache14a &&
      res14b.isNone && !cache14b &&
      res14c.isNone && !cache14c &&
      res14d == some realGrhMain && cache14d &&
      res15Tie == some realOldWtMain && !cache15Tie &&
      res15a == some realOldWtMain &&
      res15b == some realNewWtMain &&
      res15c == some realNewWtMain &&
      res16a == some realNewWtMain && cache16a &&
      res16b == some realNewWtMain &&
      res17Warm == some realGrhMain &&
      res17Inst.isNone &&
      res18Cold == some realNewExactMain && cache18Cold &&
      res18Warm == some realNewExactMain &&
      res18TieAnchored == some realNewTieMain &&
      res18TieUnanchored.isNone &&
      res19a == some realNestedPkgMain && !cache19a &&
      res19b == some realNestedPkgMain && !cache19b &&
      res19c == some realNestedDepMain &&
      res20Miss.isNone &&
      res20Found == some realLateMain
  finally
    if ← root.pathExists then
      IO.FS.removeDirAll root

/-- info: true -/
#guard_msgs in
#eval shadowedMainSourceResolutionTest

-- The compiled owner is known but its source is missing. A consumer's
-- declaration at the same position must not win, even with a warm cache.
#eval show CoreM Unit from do
  let root : System.FilePath := "/tmp" / s!"vbp-missing-owner-{← IO.monoNanosNow}"
  let owner := root / ".lake" / "packages" / "Dep"
  let lib := owner / ".lake" / "build" / "lib" / "lean"
  let olean := lib / "Claims.olean"
  let shadow := root / "Claims.lean"
  let sel : Lean.Lsp.Range := ⟨⟨0, 8⟩, ⟨0, 13⟩⟩
  try
    IO.FS.createDirAll lib
    IO.FS.writeFile olean ""
    IO.FS.writeFile shadow "theorem first : 0 = 0 := rfl\n"
    let ws ← IO.FS.realPath root
    let paths : Lean.SearchPath := [ws, owner]
    let cached := Informal.resolveCachedModuleSourcePath? ws paths (some olean)
      `Claims `first (some sel)
    -- Without an artifact, strict consumers can still verify the recorded package.
    let recordedPath := ".lake/packages/Dep/Claims.lean"
    let strict := Informal.SourceResolution.reconcileModuleRelativePath? ws `Claims recordedPath
    unless (← strict).isNone do
      throwError "Recorded dependency resolved to the consumer's declaration"
    let (cold, cacheable) ← Informal.resolveModuleSourcePath? ws paths (some olean)
      `Claims (some `first) (some sel)
    unless cold.isNone && !cacheable do
      throwError "Missing owner accepted a same-named local declaration"
    Informal.RuntimeCache.storeModuleSourcePath ws `Claims (← IO.FS.realPath shadow)
    unless (← cached).isNone do
      throwError "Warm cache bypassed the missing owner"
    let (fallback, _) ← Informal.resolveModuleSourcePath? ws [] (some olean)
      `Claims (some `first) (some sel)
    unless fallback.isNone do
      throwError "Workspace scan bypassed the missing owner"
    -- Cache-in-place imports may have no Claims.olean on LEAN_PATH.
    -- Only the chapter's portable package name survives in that case.
    let opts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
      "https://source.example.invalid/{module}#L{line}"
    let recorded := Informal.Data.ExternalDeclProvenance.outWorkspace `Claims
      (some ".lake/packages/Dep/Claims.lean")
    let ref : Informal.Data.ExternalRef := {
      written := `first, canonical := `first, present := true, provenance := recorded
      range? := some sel, selectionRange? := some sel }
    let refresh := refreshOnce opts ws
    let missing ← refresh ref
    unless missing.provenance == .outWorkspace `Claims none && missing.sourceHref?.isNone &&
        (← refresh missing).provenance == missing.provenance do
      throwError "Cache-only refresh reattached a missing dependency or invented a link"
    let source := owner / "Claims.lean"
    IO.FS.writeFile source "theorem first : True := True.intro\n"
    unless (← strict) == some recordedPath do
      throwError "Strict lookup did not recover the restored package"
    let restored ← refresh ref
    unless restored.provenance == recorded && restored.sourceHref?.isSome do
      throwError "Cache-only refresh did not resolve the restored package"
    unless (← cached) == some (← IO.FS.realPath source) do
      throwError "Restored owner source did not supersede the shadow"
  finally
    Informal.RuntimeCache.clear
    try IO.FS.removeDirAll root catch _ => pure ()

/-- Cold lookups of `Nat.recOn` (owner-name range `Nat`), `instInhabitedNat`
(syntax range `instance`), `cond_true` (`_root_.cond_true`), and `String.toName`
(`_root_.String.toName`) must produce the exact same source links regardless of
registration order. -/
private def registrationOrderIndependenceTest : CoreM Bool := do
  let template := "https://source.example.invalid/{module}#L{line}"
  let opts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate template
  let registerCold (name : Name) : CoreM (Option String × Option String) := do
    Informal.RuntimeCache.clear
    let ref ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName name)
    return (ref.provenance.sourcePath?, ref.sourceHref?)
  let (recColdPath, recColdHref) ← registerCold `Nat.recOn
  let (instColdPath, instColdHref) ← registerCold `instInhabitedNat
  let (condColdPath, condColdHref) ← registerCold `cond_true
  let (toNameColdPath, toNameColdHref) ← registerCold `String.toName
  -- Warm order: register `Nat.add` / `Bool.cond_true` first.
  Informal.RuntimeCache.clear
  let _ ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.add)
  let recWarm ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Nat.recOn)
  let instWarm ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `instInhabitedNat)
  let _ ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `Bool.cond_true)
  let condWarm ← Informal.registerExternalRefAtCurrentDir opts (Informal.Data.ExternalRef.ofName `cond_true)
  return recColdPath == some "Init/Prelude.lean" &&
    recColdPath == recWarm.provenance.sourcePath? &&
    recColdHref.isSome &&
    recColdHref == recWarm.sourceHref? &&
    instColdPath == some "Init/Prelude.lean" &&
    instColdPath == instWarm.provenance.sourcePath? &&
    instColdHref.isSome &&
    instColdHref == instWarm.sourceHref? &&
    condColdPath == some "Init/Data/Bool.lean" &&
    condColdPath == condWarm.provenance.sourcePath? &&
    condColdHref.isSome &&
    condColdHref == condWarm.sourceHref? &&
    toNameColdPath == some "Init/Meta/Defs.lean" &&
    toNameColdHref.isSome

/-- info: true -/
#guard_msgs in
#eval registrationOrderIndependenceTest

/-- Canonical external declaration capture must be invariant to chapter-local
`pp.*` options (such as `pp.universes`), open declarations, and current namespace,
and rendered static HTML must never bake chapter-local `data-bp-tex-prelude`. -/
private def canonicalOptionAndScopeInvarianceTest : CoreM Bool := do
  let env ← getEnv
  let some cinfo := env.find? `List.map | return false
  let captureUnder (opts : Options) (ns : Name) (opens : List OpenDecl) :
      CoreM (Option VersoBlueprint.DeclSnippet.ManualDeclPayload) := do
    let res ← withOptions (fun _ => opts) <|
      withTheReader Core.Context (fun ctx => { ctx with currNamespace := ns, openDecls := opens }) <|
        (Informal.DeclSnippet.captureDeclPayload `List.map cinfo).run'
    return res.toOption
  let optsDefault := ({} : Options).setBool `pp.universes false
  let optsUniverses := ({} : Options).setBool `pp.universes true |>.setBool `pp.explicit true
  let some a ← captureUnder optsDefault .anonymous [] | return false
  let some b ← captureUnder optsUniverses `CustomNs [.simple `List []] | return false
  let html := (Informal.DeclSnippet.renderDeclSnippetSelfContained a.exports a.snippet).render
  return a == b &&
    !html.contains "data-bp-tex-prelude="

/-- info: true -/
#guard_msgs in
#eval canonicalOptionAndScopeInvarianceTest

/- Merging canonical `ExternalDeclSnippet` entries across modules deduplicates equal
payloads and reports unequal payloads with order-independent conflict diagnostics,
including with three contributors (`A` and `C` identical, `B` differing). -/
/-- info: true -/
#guard_msgs in
#eval
  let payloadA : VersoBlueprint.DeclSnippet.ManualDeclPayload := {
    exports := { tokens := #[], messageContents := #[], goals := #[], code := #[] }
    snippet := {
      decl := "List.map"
      declKind := .«def»
      signatureWide := 0
    }
  }
  let payloadB : VersoBlueprint.DeclSnippet.ManualDeclPayload := {
    exports := { tokens := #[], messageContents := #[], goals := #[], code := #[] }
    snippet := {
      decl := "List.map"
      declKind := .«theorem»
      signatureWide := 0
    }
  }
  let entryA : Informal.ExternalDeclSnippetEntry := { decl := `List.map, moduleName := `ModA, payload := payloadA }
  let entryB1 : Informal.ExternalDeclSnippetEntry := { decl := `List.map, moduleName := `ModB, payload := payloadA }
  let entryB2 : Informal.ExternalDeclSnippetEntry := { decl := `List.map, moduleName := `ModB, payload := payloadB }
  let entryC : Informal.ExternalDeclSnippetEntry := { decl := `List.map, moduleName := `ModC, payload := payloadA }
  let insertAll (entries : List Informal.ExternalDeclSnippetEntry) : Informal.ExternalDeclSnippetState :=
    entries.foldl Informal.ExternalDeclSnippetState.insert {}
  let dedupAB := insertAll [entryA, entryB1]
  let dedupBA := insertAll [entryB1, entryA]
  let conflictABC := insertAll [entryA, entryB2, entryC]
  let conflictBCA := insertAll [entryB2, entryC, entryA]
  let conflictCBA := insertAll [entryC, entryB2, entryA]
  let expectedConflict : Informal.ExternalDeclSnippetConflict := {
    decl := `List.map, firstModule := `ModA, secondModule := `ModB
  }
  dedupAB.conflicts.isEmpty &&
    dedupBA.conflicts.isEmpty &&
    (dedupAB.groups.get? `List.map).any (fun bs => bs.size == 1 && bs[0]!.1 == payloadA) &&
    (dedupBA.groups.get? `List.map).any (fun bs => bs.size == 1 && bs[0]!.1 == payloadA) &&
    conflictABC.conflicts == #[expectedConflict] &&
    conflictBCA.conflicts == #[expectedConflict] &&
    conflictCBA.conflicts == #[expectedConflict]

/-- The project refresher and `externalDeclHeaderSourceOfRef?`
pass the resolved origin link directly when rendering, while `present = false` and
explicit `renderError?` always take precedence over stored canonical snippets. -/
private def projectSourceLinkAndOccurrencePrecedenceTest : CoreM Bool := do
  let workspace ← Informal.workspaceRoot
  let optsChapter := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://chapter.example.invalid/{module}#L{line}"
  let optsProject := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://project.example.invalid/{module}#L{line}"
  let ref ← Informal.registerExternalRef optsChapter workspace
    (Informal.Data.ExternalRef.ofName `sorryImportCompleteDef)
  let refreshed ← refreshOnce optsProject workspace ref
  let lookupSnippet := Informal.externalDeclSnippetPairLookup? (← getEnv)
  let rendered := (Informal.ExternalCode.renderPreviewHtml #[refreshed] lookupSnippet).render
  let missingOccurrence := { refreshed with present := false }
  let missingHtml := (Informal.ExternalCode.renderPreviewHtml #[missingOccurrence] lookupSnippet).render
  let erroredOccurrence := { refreshed with
    renderError? := some (.exception refreshed.canonical "occurrence error") }
  let erroredHtml := (Informal.ExternalCode.renderPreviewHtml #[erroredOccurrence] lookupSnippet).render
  return (ref.sourceHref?.any (·.contains "chapter.example.invalid")) &&
    (refreshed.sourceHref?.any (·.contains "project.example.invalid")) &&
    rendered.contains "https://project.example.invalid/" &&
    !rendered.contains "https://chapter.example.invalid/" &&
    missingHtml.contains "declaration not found" &&
    erroredHtml.contains "occurrence error"

/-- info: true -/
#guard_msgs in
#eval projectSourceLinkAndOccurrencePrecedenceTest

namespace CanonicalDeclNsFixture

/-- Sample namespaced definition. -/
def sampleDef : Nat := 1

/-- Sample namespaced inductive. -/
inductive SampleStage where
  /-- Initial stage. -/
  | initial
  /-- Next stage. -/
  | step (n : Nat)

end CanonicalDeclNsFixture

/-- Capturing and rendering a namespaced declaration pins `currNamespace` to its defining namespace:
top-level signatures still preserve the muted full namespace (`bp_decl_namespace`),
inductive constructors keep concise single-line return types (`initial : SampleStage`),
and payloads are identical regardless of chapter-local `open` or `pp.*` options. -/
private def canonicalDefiningNamespaceTest : MetaM Unit := do
  let env ← getEnv
  let some defInfo := env.find? ``CanonicalDeclNsFixture.sampleDef
    | throwError "missing sampleDef"
  let some indInfo := env.find? ``CanonicalDeclNsFixture.SampleStage
    | throwError "missing SampleStage"
  let .ok defPayload ← Informal.DeclSnippet.captureDeclPayload ``CanonicalDeclNsFixture.sampleDef defInfo
    | throwError "capture sampleDef failed"
  let .ok indOutside ← Informal.DeclSnippet.captureDeclPayload ``CanonicalDeclNsFixture.SampleStage indInfo
    | throwError "capture SampleStage failed"
  let .ok indOpened ←
    withTheReader Core.Context
      (fun ctx => { ctx with openDecls := [.simple `Verso.VersoBlueprintTests.ExternalDeclRender.CanonicalDeclNsFixture []] }) <|
    withOptions (fun opts => opts.setBool `pp.universes true) <|
      Informal.DeclSnippet.captureDeclPayload ``CanonicalDeclNsFixture.SampleStage indInfo
    | throwError "capture SampleStage opened failed"
  let defHtml :=
    (Informal.DeclSnippet.renderDeclSnippetSelfContained defPayload.exports defPayload.snippet).render
  let indBody :=
    (Informal.DeclSnippet.renderDeclSnippetSelfContained indOutside.exports indOutside.snippet).render
  let ctorSection :=
    match indBody.splitOn "<div class=\"constructor\">" with
    | _ :: rest :: _ => rest
    | _ => ""
  unless defHtml.contains "bp_decl_namespace" && defHtml.contains "CanonicalDeclNsFixture." do
    throwError "defHtml lost bp_decl_namespace: {defHtml}"
  unless indOutside == indOpened do
    throwError "indOutside != indOpened"
  unless ctorSection.contains ">initial<span" &&
      ctorSection.contains ">SampleStage<span" &&
      !ctorSection.contains "CanonicalDeclNsFixture.SampleStage<" &&
      !ctorSection.contains ">SampleStage.initial<" do
    throwError "ctorSection mismatch: {ctorSection}"

#eval canonicalDefiningNamespaceTest

/-- Capture-time path relativization keeps workspace files, shared-Git-repo sibling
packages (`../...`), and `.lake/packages/...` portable while dropping host-only paths
outside the repo (such as toolchains or `/tmp/...`). -/
private def capturePathRelativizationTest : IO Bool := do
  let tmpRoot : System.FilePath := "/tmp" / s!"vbp-relpath-test-{← IO.monoNanosNow}"
  let repoRoot := tmpRoot / "repo"
  let wsDir := repoRoot / "blueprint"
  let wsFile := wsDir / "Chapters" / "Ch1.lean"
  let siblingFile := repoRoot / "Lib" / "Core.lean"
  let lakePkgFile := wsDir / ".lake" / "packages" / "mathlib" / "Mathlib" / "Basic.lean"
  let sharedDepDir := tmpRoot / "shared" / "Dep"
  let sharedDepMain := sharedDepDir / "Main.lean"
  let symlinkedLakeDep := wsDir / ".lake" / "packages" / "Dep"
  let symlinkedLakeDepMain := symlinkedLakeDep / "Main.lean"
  let unrelatedLakePkgFile := tmpRoot / "other-checkout" / ".lake" / "packages" / "Dep" / "Main.lean"
  let outsideFile := tmpRoot / "outside" / "Init" / "Prelude.lean"
  let producerRoot := tmpRoot / "producer"
  let producerSub := producerRoot / "sub"
  let producerNote := producerRoot / "Note.lean"
  let consumerNote := wsDir / "Note.lean"
  let symlinkAlias := wsDir / "alias"
  try
    IO.FS.createDirAll (wsDir / "Chapters")
    IO.FS.createDirAll (repoRoot / "Lib")
    IO.FS.createDirAll (wsDir / ".lake" / "packages" / "mathlib" / "Mathlib")
    IO.FS.createDirAll sharedDepDir
    IO.FS.createDirAll (tmpRoot / "other-checkout" / ".lake" / "packages" / "Dep")
    IO.FS.createDirAll (tmpRoot / "outside" / "Init")
    IO.FS.createDirAll producerSub
    IO.FS.writeFile wsFile ""
    IO.FS.writeFile siblingFile ""
    IO.FS.writeFile lakePkgFile ""
    IO.FS.writeFile sharedDepMain ""
    IO.FS.writeFile unrelatedLakePkgFile ""
    IO.FS.writeFile outsideFile ""
    IO.FS.writeFile producerNote ""
    IO.FS.writeFile consumerNote ""
    let lnOut ← IO.Process.output { cmd := "ln", args := #["-s", producerSub.toString, symlinkAlias.toString] }
    let lnDepOut ← IO.Process.output { cmd := "ln", args := #["-s", sharedDepDir.toString, symlinkedLakeDep.toString] }
    let gitInit ← IO.Process.output { cmd := "git", args := #["-C", repoRoot.toString, "init", "-q"] }
    if gitInit.exitCode != 0 || lnOut.exitCode != 0 || lnDepOut.exitCode != 0 then
      return false
    let inWs ← Informal.SourcePath.relativizeWorkspacePath? wsDir wsFile
    let sibling ← Informal.SourcePath.relativizeWorkspacePath? wsDir siblingFile
    let lakePkg ← Informal.SourcePath.relativizeWorkspacePath? wsDir lakePkgFile
    let symlinkedLakePkg ← Informal.SourcePath.relativizeWorkspacePath? wsDir symlinkedLakeDepMain
    let symlinkedLakePkgCanon ← Informal.SourcePath.relativizeWorkspacePath? wsDir sharedDepMain
    let escapedFile := symlinkedLakeDep / "Outside.lean"
    let link ← IO.Process.output { cmd := "ln", args := #["-s", outsideFile.toString, escapedFile.toString] }
    unless link.exitCode == 0 do return false
    unless (← Informal.SourcePath.relativizeWorkspacePath? wsDir escapedFile).isNone do
      throw <| IO.userError "A file symlink escaping a Lake package was reported as package source"
    let unrelatedLakePkg ← Informal.SourcePath.relativizeWorkspacePath? wsDir unrelatedLakePkgFile
    let outside ← Informal.SourcePath.relativizeWorkspacePath? wsDir outsideFile
    let fileUri ← Informal.SourcePath.relativizeWorkspacePath? wsDir (System.FilePath.mk s!"file://{wsFile}")
    let relInput ← Informal.SourcePath.relativizeWorkspacePath? wsDir (System.FilePath.mk "./Chapters/Ch1.lean")
    let relSibling ← Informal.SourcePath.relativizeWorkspacePath? wsDir (System.FilePath.mk "../Lib/Core.lean")
    let relEscape ← Informal.SourcePath.relativizeWorkspacePath? wsDir (System.FilePath.mk "../../outside/Init/Prelude.lean")
    let symlinkEscape ← Informal.SourcePath.relativizeWorkspacePath? wsDir (System.FilePath.mk "alias/../Note.lean")
    let textRangeErrs :=
      (({ path := "file:///home/alice/paper.tex", startLine := 1, endLine := 1 } : Informal.Source.TextRange).validationErrors)
    let winRangeErrs :=
      (({ path := "C:\\work\\paper.tex", startLine := 1, endLine := 1 } : Informal.Source.TextRange).validationErrors)
    let interiorBackslashErrs :=
      (({ path := "pages\\section.tex", startLine := 1, endLine := 1 } : Informal.Source.TextRange).validationErrors)
    let absPdfErrs :=
      (({ path := "/home/example/private/page.pdf" } : Informal.Source.PdfSpan).validationErrors)
    let modRel := Informal.SourcePath.moduleRelativeLeanPath? `Init.Prelude
    let modRelAnon := Informal.SourcePath.moduleRelativeLeanPath? Name.anonymous
    let modSrcMatch := Informal.SourcePath.moduleRelativeSourcePath?
      `Pkg.Sub.Mod (System.FilePath.mk "/tmp/vbp-outside/Pkg/Sub/Mod.lean")
    let modSrcMismatch := Informal.SourcePath.moduleRelativeSourcePath?
      `Pkg.Sub.Mod (System.FilePath.mk "/tmp/vbp-outside/Other.lean")
    let httpsPdfErrs :=
      (({ path := "https://cdn.example.org/paper.pdf" } : Informal.Source.PdfSpan).validationErrors)
    return inWs == some "Chapters/Ch1.lean" &&
      sibling == some "../Lib/Core.lean" &&
      lakePkg == some ".lake/packages/mathlib/Mathlib/Basic.lean" &&
      symlinkedLakePkg == some ".lake/packages/Dep/Main.lean" &&
      symlinkedLakePkgCanon == some ".lake/packages/Dep/Main.lean" &&
      unrelatedLakePkg == none &&
      outside == none &&
      fileUri == none &&
      relInput == some "Chapters/Ch1.lean" &&
      relSibling == some "../Lib/Core.lean" &&
      relEscape == none &&
      symlinkEscape == none &&
      modRel == some "Init/Prelude.lean" &&
      modRelAnon == none &&
      modSrcMatch == some "Pkg/Sub/Mod.lean" &&
      modSrcMismatch == none &&
      !textRangeErrs.isEmpty &&
      !winRangeErrs.isEmpty &&
      !interiorBackslashErrs.isEmpty &&
      !absPdfErrs.isEmpty &&
      httpsPdfErrs.isEmpty
  finally
    try IO.FS.removeDirAll tmpRoot catch _ => pure ()

/-- info: true -/
#guard_msgs in
#eval capturePathRelativizationTest

private def initConsumerShadowRepo (repoDir : System.FilePath)
    (shadowRelPath : System.FilePath) (shadowContents : String) : CoreM Unit := do
  let shadowPath := repoDir / shadowRelPath
  IO.FS.createDirAll (shadowPath.parent.getD repoDir)
  IO.FS.writeFile shadowPath shadowContents
  let runGit (args : Array String) : CoreM Unit := do
    let out ← IO.Process.output { cmd := "git", args := #["-C", repoDir.toString] ++ args }
    unless out.exitCode == 0 do
      throwError "git {args} failed in {repoDir}: {out.stderr}"
  runGit #["init", "-q"]
  runGit #["config", "user.email", "test@example.invalid"]
  runGit #["config", "user.name", "Test"]
  runGit #["remote", "add", "origin", "https://github.com/consumer-org/consumer-repo.git"]
  runGit #["add", "."]
  runGit #["commit", "--no-gpg-sign", "-qm", "init"]

/-- Templates keep host paths out of links. Refresh resolves the owning module
and uses the project options even when the chapter supplied another template. -/
private def templatePortabilityAndRefreshParityTest : CoreM Bool := do
  let workspace ← Informal.workspaceRoot
  let pathOpts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://chapter.example.invalid/{path}#L{line}"
  let wsRef ← Informal.registerExternalRef pathOpts workspace
    (Informal.Data.ExternalRef.ofName `sorryImportCompleteDef)
  let wsRefreshed ← refreshOnce pathOpts workspace wsRef
  let wsUrlOk :=
    wsRef.sourceHref?.any (fun u =>
      u.startsWith "https://chapter.example.invalid/tests/VersoBlueprintTests/SorryImport/Provider.lean#L" &&
      !u.contains workspace.toString) &&
    wsRefreshed.sourceHref? == wsRef.sourceHref?
  -- Out-of-workspace `Nat.recOn`: `{path}`/`{relpath}` cannot leak host paths (returns `none`),
  -- `{module}` works on both capture and refresh, and refreshing with empty options clears
  -- a chapter-specific template override instead of preserving it.
  let recPathRef ← Informal.registerExternalRef pathOpts workspace
    (Informal.Data.ExternalRef.ofName `Nat.recOn)
  let modOpts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://chapter.example.invalid/{module}#L{line}"
  let recModRef ← Informal.registerExternalRef modOpts workspace
    (Informal.Data.ExternalRef.ofName `Nat.recOn)
  let recModRefreshed ← refreshOnce modOpts workspace recModRef
  let recCleared ← refreshOnce ({} : Options) workspace recModRef
  -- Two-repo same-filename control: refreshing `sorryImportCompleteDef` against a different
  -- workspace that has its own file at the same relative path must still resolve via the
  -- owning module's `.olean`/source search path rather than binding to the consumer's file.
  let tmpConsumer : System.FilePath := "/tmp" / s!"vbp-consumer-repo-{← IO.monoNanosNow}"
  try
    initConsumerShadowRepo tmpConsumer
      ("tests" / "VersoBlueprintTests" / "SorryImport" / "Provider.lean")
      "def fakeConsumerShadow := 0\n"
    let autoRef ← Informal.registerExternalRef ({} : Options) workspace
      (Informal.Data.ExternalRef.ofName `sorryImportCompleteDef)
    let autoRefreshedInConsumer ← refreshOnce ({} : Options) tmpConsumer autoRef
    let producerNotHijacked :=
      !(autoRefreshedInConsumer.sourceHref?.any (·.contains "consumer-org/consumer-repo")) &&
      autoRefreshedInConsumer.sourceHref? == autoRef.sourceHref? &&
      autoRefreshedInConsumer.provenance == .outWorkspace `VersoBlueprintTests.SorryImport.Provider none
    -- Symlinked `.lake/packages/Dep` dependency: `registerExternalRef` and
    -- The project refresher must preserve `.lake/packages/Dep/...` provenance
    -- and `{relpath}` URLs even after module-source discovery canonicalizes the path.
    let tmpDepWs := tmpConsumer / "symlink-dep-ws"
    let tmpDepLink := tmpDepWs / ".lake" / "packages" / "Dep"
    IO.FS.createDirAll (tmpDepWs / ".lake" / "packages")
    let lnDep ← IO.Process.output { cmd := "ln", args := #["-s", workspace.toString, tmpDepLink.toString] }
    let relPathOpts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
      "https://dep.example.invalid/{relpath}#L{line}"
    let symlinkReg ← Informal.registerExternalRef relPathOpts tmpDepWs
      (Informal.Data.ExternalRef.ofName `sorryImportCompleteDef)
    let symlinkRefreshed ← refreshOnce relPathOpts tmpDepWs symlinkReg
    let expectedDepRel := ".lake/packages/Dep/tests/VersoBlueprintTests/SorryImport/Provider.lean"
    let symlinkDepOk :=
      lnDep.exitCode == 0 &&
      symlinkReg.provenance == .outWorkspace `VersoBlueprintTests.SorryImport.Provider (some expectedDepRel) &&
      symlinkReg.sourceHref?.any (·.startsWith s!"https://dep.example.invalid/{expectedDepRel}#L") &&
      symlinkRefreshed.provenance == symlinkReg.provenance &&
      symlinkRefreshed.sourceHref? == symlinkReg.sourceHref?
    -- Even an available declaration cannot supply a missing recorded owner.
    let unknown ← refreshOnce modOpts workspace { wsRef with provenance := .unknown }
    return wsUrlOk &&
      recPathRef.sourceHref?.isNone &&
      recModRef.sourceHref?.isSome &&
      recModRefreshed.sourceHref? == recModRef.sourceHref? &&
      !(recCleared.sourceHref?.any (·.contains "chapter.example.invalid")) &&
      producerNotHijacked &&
      symlinkDepOk &&
      unknown.provenance == .unknown && unknown.sourceHref?.isNone
  finally
    try IO.FS.removeDirAll tmpConsumer catch _ => pure ()

/-- info: true -/
#guard_msgs in
#eval templatePortabilityAndRefreshParityTest

/-- Exercise `makeExternalRefRefresher` directly: session cache hits (verified across
filesystem deletion), distinct templates over one environment, distinct
fallback ranges and provenance for the same canonical declaration in one session, and
fresh-session relocation into another checkout with independent path and range assertions. -/
private def externalRefRefreshSessionTest : CoreM Unit := IO.FS.withTempDir fun tmpRoot => do
  let workspace ← Informal.workspaceRoot
  let ws := tmpRoot / "ws"
  let depA := ws / ".lake" / "packages" / "DepA"
  let depB := ws / ".lake" / "packages" / "DepB"
  let depAClaims := depA / "Claims.lean"
  let depBClaims := depB / "Claims.lean"
  let claimsText := "theorem first : True := True.intro\ntheorem second : True := True.intro\n"
  let selFirst : Lean.Lsp.Range := ⟨⟨0, 8⟩, ⟨0, 13⟩⟩
  let fullFirst : Lean.Lsp.Range := ⟨⟨0, 0⟩, ⟨0, 34⟩⟩
  let spanTwoLines : Lean.Lsp.Range := ⟨⟨0, 0⟩, ⟨1, 35⟩⟩
  let badSel : Lean.Lsp.Range := ⟨⟨1, 8⟩, ⟨1, 14⟩⟩
  let provA := Informal.Data.ExternalDeclProvenance.outWorkspace `Claims
    (some ".lake/packages/DepA/Claims.lean")
  let provB := Informal.Data.ExternalDeclProvenance.outWorkspace `Claims
    (some ".lake/packages/DepB/Claims.lean")
  let tplOpts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://session.example.invalid/{relpath}#L{line}:{column}-L{endLine}:{endColumn}"
  let altTplOpts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://alt.example.invalid/{relpath}?lines={line}-{endLine}"
  try
    Informal.RuntimeCache.clear
    IO.FS.createDirAll depA
    IO.FS.createDirAll depB
    IO.FS.writeFile depAClaims claimsText
    IO.FS.writeFile depBClaims claimsText
    let refA1 : Informal.Data.ExternalRef := {
      written := `first, canonical := `first, present := true, provenance := provA
      range? := some fullFirst, selectionRange? := some selFirst
    }
    let refresh ← Informal.makeExternalRefRefresher tplOpts ws
    let altRefresh ← Informal.makeExternalRefRefresher altTplOpts ws
    let firstRes ← liftM <| refresh refA1
    let altRes ← liftM <| altRefresh refA1
    let expectedA1 := "https://session.example.invalid/.lake/packages/DepA/Claims.lean#L1:0-L1:34"
    let expectedAltA1 := "https://alt.example.invalid/.lake/packages/DepA/Claims.lean?lines=1-1"
    unless firstRes.provenance == provA && firstRes.sourceHref? == some expectedA1 do
      throwError "Initial refresher call failed: prov={repr firstRes.provenance}, href={repr firstRes.sourceHref?}"
    unless altRes.provenance == provA && altRes.sourceHref? == some expectedAltA1 do
      throwError "Second template over one environment failed: prov={repr altRes.provenance}, href={repr altRes.sourceHref?}"
    -- Remove Claims.lean and clear process RuntimeCache: a second refresh on the same refresher
    -- must return its bound cached result, while a fresh refresher sees deletion.
    IO.FS.removeFile depAClaims
    Informal.RuntimeCache.clear
    let absent ← refresh { firstRes with present := false }
    unless absent.sourceHref?.isNone do
      throwError "An absent declaration kept a link from an earlier lookup"
    let scopedName := Lean.addMacroScope `RefreshTest refA1.canonical 1
    let hitRes ← refresh { refA1 with canonical := scopedName, written := `Alias }
    unless hitRes.canonical == scopedName && hitRes.written == `Alias do
      throwError "A cache hit replaced the reference's own spelling"
    let altHitRes ← liftM <| altRefresh refA1
    unless hitRes.provenance == provA && hitRes.sourceHref? == some expectedA1 &&
        altHitRes.provenance == provA && altHitRes.sourceHref? == some expectedAltA1 do
      throwError "Expected bound refresher cache hit after file removal, got href={repr hitRes.sourceHref?}, altHref={repr altHitRes.sourceHref?}"
    let freshAfterDelete ← Informal.makeExternalRefRefresher tplOpts ws
    let missRes ← liftM <| freshAfterDelete refA1
    unless missRes.provenance == .outWorkspace `Claims none && missRes.sourceHref?.isNone do
      throwError "Fresh refresher after file removal should report missing file, got prov={repr missRes.provenance}, href={repr missRes.sourceHref?}"
    -- Restore DepA/Claims.lean and test distinct fallback ranges & provenance for the same canonical
    -- declaration inside one refresher.
    IO.FS.writeFile depAClaims claimsText
    Informal.RuntimeCache.clear
    let multiRefresh ← Informal.makeExternalRefRefresher tplOpts ws
    let mA1 ← liftM <| multiRefresh refA1
    let refA2 := { refA1 with range? := some spanTwoLines }
    let mA2 ← liftM <| multiRefresh refA2
    let refB1 := { refA1 with provenance := provB }
    let mB1 ← liftM <| multiRefresh refB1
    let refBadSel := { refA1 with selectionRange? := some badSel }
    let mBad ← liftM <| multiRefresh refBadSel
    let expectedA2 := "https://session.example.invalid/.lake/packages/DepA/Claims.lean#L1:0-L2:35"
    let expectedB1 := "https://session.example.invalid/.lake/packages/DepB/Claims.lean#L1:0-L1:34"
    unless mA1.provenance == provA && mA1.sourceHref? == some expectedA1 &&
        mA2.provenance == provA && mA2.sourceHref? == some expectedA2 &&
        mB1.provenance == provB && mB1.sourceHref? == some expectedB1 &&
        mBad.provenance == .outWorkspace `Claims none && mBad.sourceHref?.isNone do
      throwError "Distinct fallback ranges/provenance collided in ExternalRefRefresher"
    -- Relocation: fresh refreshers in a separate consumer checkout (with a same-named shadow file)
    -- and in a symlinked `.lake/packages/Dep` checkout, asserting paths and ranges independently.
    let provider := `VersoBlueprintTests.SorryImport.Provider
    let providerPath := "tests/VersoBlueprintTests/SorryImport/Provider.lean"
    let recorded (decl : Name) : Informal.Data.ExternalRef := {
      written := decl, canonical := decl, present := true
      provenance := .inWorkspace provider providerPath
      -- A live range must replace both stale fields, even on a later lookup in the same module.
      range? := some fullFirst, selectionRange? := some badSel
    }
    let liveRangesFor (decl : Name) : CoreM (Lean.Lsp.Range × Lean.Lsp.Range) := do
      let some ranges ← findDeclarationRanges? decl
        | throwError "Missing live declaration ranges for {decl}"
      return (ranges.range.toLspRange, ranges.selectionRange.toLspRange)
    let recordedRef := recorded `sorryImportCompleteDef
    let (liveRange, liveSel) ← liveRangesFor recordedRef.canonical
    let startLine := liveRange.start.line + 1
    let endLine := liveRange.end.line + 1
    let expectedFrag :=
      if endLine > startLine then s!"#L{startLine}-L{endLine}" else s!"#L{startLine}"
    let consumerWs := tmpRoot / "consumer-repo"
    initConsumerShadowRepo consumerWs
      ("tests" / "VersoBlueprintTests" / "SorryImport" / "Provider.lean")
      "def sorryImportCompleteDef : Nat := 999\n"
    let consumerRefresh ← Informal.makeExternalRefRefresher ({} : Options) consumerWs
    let consumerRef1 ← liftM <| consumerRefresh recordedRef
    let consumerRef2 ← liftM <| consumerRefresh recordedRef
    unless consumerRef1.provenance == .outWorkspace provider none &&
        consumerRef1.range? == some liveRange &&
        consumerRef1.selectionRange? == some liveSel &&
        !(consumerRef1.sourceHref?.any (·.contains "consumer-org/consumer-repo")) &&
        consumerRef1.sourceHref?.all (·.endsWith s!"/{providerPath}{expectedFrag}") &&
        consumerRef2 == consumerRef1 do
      throwError "Consumer checkout refresher failed: prov={repr consumerRef1.provenance}, href={repr consumerRef1.sourceHref?}"
    let symlinkWs := tmpRoot / "symlink-dep-ws"
    let symlinkLink := symlinkWs / ".lake" / "packages" / "Dep"
    IO.FS.createDirAll (symlinkWs / ".lake" / "packages")
    let lnDep ← IO.Process.output { cmd := "ln", args := #["-s", workspace.toString, symlinkLink.toString] }
    unless lnDep.exitCode == 0 do
      throwError "Could not create symlinked Dep workspace: {lnDep.stderr}"
    let depOpts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
      "https://dep.example.invalid/{relpath}#L{line}-L{endLine}"
    let depRefresh ← Informal.makeExternalRefRefresher depOpts symlinkWs
    let expectedDepRel := s!".lake/packages/Dep/{providerPath}"
    -- Force each declaration through a path-cache miss while sharing the session's
    -- module evidence. Check each declaration against its own live ranges.
    for decl in #[`sorryImportHiddenHelper, `sorryImportStandardAxioms, `sorryImportCompleteDef,
        `sorryImportExposedComplete] do
      Informal.RuntimeCache.clear
      let (range, selection) ← liveRangesFor decl
      let depRef ← liftM <| depRefresh (recorded decl)
      let expectedHref := s!"https://dep.example.invalid/{expectedDepRel}#L{range.start.line + 1}-L{range.end.line + 1}"
      unless depRef.provenance == .outWorkspace provider (some expectedDepRel) &&
          depRef.range? == some range && depRef.selectionRange? == some selection &&
          depRef.sourceHref? == some expectedHref do
        throwError "Symlinked Dep refresher failed for {decl}: {repr depRef.provenance}, {repr depRef.sourceHref?}"
  finally
    Informal.RuntimeCache.clear

#eval externalRefRefreshSessionTest

end Verso.VersoBlueprintTests.ExternalDeclRender
