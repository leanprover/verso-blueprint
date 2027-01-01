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
    let add ← Informal.registerExternalRef (Informal.Data.ExternalRef.ofName `Nat.add)
    let mul ← Informal.registerExternalRef (Informal.Data.ExternalRef.ofName `Nat.mul)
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
    let ref ← Informal.registerExternalRef (Informal.Data.ExternalRef.ofName `Nat.add)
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
    let sameDef ← Informal.registerExternalRef
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderDef)
    let sameAbbrev ← Informal.registerExternalRef
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderAbbrev)
    let sameUnsafeDef ← Informal.registerExternalRef
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeDef)
    let sameUnsafeAbbrev ← Informal.registerExternalRef
      (Informal.Data.ExternalRef.ofName `Verso.VersoBlueprintTests.ExternalDeclRender.sameModuleRenderUnsafeAbbrev)
    let importedDef ← Informal.registerExternalRef
      (Informal.Data.ExternalRef.ofName `Nat.add)
    let importedThm ← Informal.registerExternalRef
      (Informal.Data.ExternalRef.ofName `Nat.add_assoc)
    let missing ← Informal.registerExternalRef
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
private def providerSources (root : System.FilePath) : Informal.SourceResolution.LakeSources :=
  ({} : Informal.SourceResolution.LakeSources).insert `VersoBlueprintTests.SorryImport.Provider (root / "tests")

private def refreshOnce (opts : Options) (root : System.FilePath)
    (ref : Informal.Data.ExternalRef) : CoreM Informal.Data.ExternalRef := do
  let refresh ← Informal.makeExternalRefRefresher opts root (some (providerSources root))
  liftM <| refresh ref

/-- Template substitutions use the selected source and the declaration range. -/
private def importedSourceLinkControl : CoreM Bool := do
  let workspace ← Informal.workspaceRoot
  let relative := "tests/VersoBlueprintTests/SorryImport/Provider.lean"
  let reference := Informal.Data.ExternalRef.ofName `sorryImportCompleteDef
  let template := "https://source.example.invalid/{repoRelpath}#L{line}"
  let options := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate template
  let registered ← Informal.registerExternalRef reference
  let custom ← refreshOnce options workspace registered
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

-- Layout discovery remains available to standalone consumers.
#eval show IO Unit from do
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
    throw <| IO.userError "Unexpected module artifact owner"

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
  let optsProject := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    "https://project.example.invalid/{module}#L{line}"
  let ref ← Informal.registerExternalRef
    (Informal.Data.ExternalRef.ofName `sorryImportCompleteDef)
  let refreshed ← refreshOnce optsProject workspace ref
  let lookupSnippet := Informal.externalDeclSnippetPairLookup? (← getEnv)
  let rendered := (Informal.ExternalCode.renderPreviewHtml #[refreshed] lookupSnippet).render
  let missingOccurrence := { refreshed with present := false }
  let missingHtml := (Informal.ExternalCode.renderPreviewHtml #[missingOccurrence] lookupSnippet).render
  let erroredOccurrence := { refreshed with
    renderError? := some (.exception refreshed.canonical "occurrence error") }
  let erroredHtml := (Informal.ExternalCode.renderPreviewHtml #[erroredOccurrence] lookupSnippet).render
  return ref.sourceHref?.isNone && ref.provenance.sourcePath?.isNone &&
    (refreshed.sourceHref?.any (·.contains "project.example.invalid")) &&
    rendered.contains "https://project.example.invalid/" &&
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

private def gitIn (dir : System.FilePath) (args : Array String) : IO Unit := do
  discard <| IO.Process.run { cmd := "git", args := #["-C", dir.toString] ++ args }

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
    gitIn repoRoot #["init", "-q"]
    if lnOut.exitCode != 0 || lnDepOut.exitCode != 0 then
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
    (shadowRelPath : System.FilePath) (shadowContents : String) : IO Unit := do
  let shadowPath := repoDir / shadowRelPath
  IO.FS.createDirAll (shadowPath.parent.getD repoDir)
  IO.FS.writeFile shadowPath shadowContents
  let runGit := gitIn repoDir
  runGit #["init", "-q"]
  runGit #["config", "user.email", "test@example.invalid"]
  runGit #["config", "user.name", "Test"]
  runGit #["remote", "add", "origin", "https://github.com/consumer-org/consumer-repo.git"]
  runGit #["add", "."]
  runGit #["commit", "--no-gpg-sign", "-qm", "init"]

-- Two projects can link the same reference differently. The selected owner,
-- never a same-named file in the consuming repository, determines the source.
#eval show CoreM Unit from IO.FS.withTempDir fun tmp => do
  let workspace ← Informal.workspaceRoot
  let provider := `VersoBlueprintTests.SorryImport.Provider
  let relative := "tests/VersoBlueprintTests/SorryImport/Provider.lean"
  let registered ← Informal.registerExternalRef (Informal.Data.ExternalRef.ofName `sorryImportCompleteDef)
  let template (field : String) := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate
    ("https://source.example.invalid/{" ++ field ++ "}#L{line}")
  let dirs := providerSources workspace
  let refresh ← Informal.makeExternalRefRefresher (template "path") workspace (some dirs)
  let localRef ← refresh registered
  unless localRef.provenance == .inWorkspace provider relative &&
      localRef.sourceHref?.any (·.startsWith s!"https://source.example.invalid/{relative}#L") do
    throwError "expected project source link"
  let stale ← refresh { registered with range? := some ⟨⟨30, 0⟩, ⟨31, 0⟩⟩ }
  unless stale.sourceHref? == localRef.sourceHref? && stale.range? == localRef.range? do
    throwError "live ranges must win"
  for prior in #[Informal.Data.ExternalDeclProvenance.unknown, .outWorkspace `Other none] do
    let other ← refresh { localRef with provenance := prior }
    unless other.provenance == prior && other.sourceHref?.isNone do
      throwError "an absent or inconsistent recorded owner must not acquire a link"
  for missing in #[dirs.insert provider (tmp / "missing"), ({} : Informal.SourceResolution.LakeSources)] do
    let unresolved ← Informal.makeExternalRefRefresher (template "path") workspace (some missing)
    let result ← unresolved localRef
    unless result.sourceHref?.isNone && result.provenance.sourcePath?.isNone do
      throwError "a missing build input must not fall through to the local file"

  let consumer := tmp / "consumer"
  initConsumerShadowRepo consumer relative "def fakeConsumerShadow := 0\n"
  let auto ← Informal.makeExternalRefRefresher {} consumer (some dirs)
  let outside ← auto registered
  unless outside.provenance == .outWorkspace provider none &&
      !(outside.sourceHref?.any (·.contains "consumer-org/consumer-repo")) do
    throwError "a file in the consumer repository hijacked the original"
  let link := consumer / ".lake" / "packages" / "Dep"
  IO.FS.createDirAll (consumer / ".lake" / "packages")
  let ln ← IO.Process.output { cmd := "ln", args := #["-s", workspace.toString, link.toString] }
  unless ln.exitCode == 0 do throwError "{ln.stderr}"
  let dep ← Informal.makeExternalRefRefresher (template "relpath") consumer
    (some (dirs.insert provider (link / "tests")))
  let relocated ← dep localRef
  let depPath := ".lake/packages/Dep/" ++ relative
  unless relocated.provenance == .outWorkspace provider (some depPath) &&
      relocated.sourceHref?.any (·.startsWith s!"https://source.example.invalid/{depPath}#L") do
    throwError "expected a portable symlinked dependency path"

  let recursor ← Informal.registerExternalRef (Informal.Data.ExternalRef.ofName `Nat.recOn)
  let moduleLink ← Informal.makeExternalRefRefresher (template "module") workspace (some dirs)
  let toolchain ← moduleLink recursor
  unless toolchain.sourceHref?.isSome && (← refresh toolchain).sourceHref?.isNone do
    throwError "toolchain module links must not expose host paths"

-- The ranges come from the working file. Neither Git's index nor an unrelated edit
-- tells us whether those lines exist in the pinned commit.
#eval IO.FS.withTempDir fun root => do
  let src := root / "Src"
  let file := src / "Example.lean"
  let text := "def exampleValue := 1\n"
  try
    initConsumerShadowRepo root ("Src" / "Example.lean") text
    let some commit ← Informal.Git.fullCommitAt? root | throw <| IO.userError "missing commit"
    let base := s!"https://github.com/consumer-org/consumer-repo/blob/{commit}/Src"
    let check := fun (name : String) (line : Nat) (expected : Option String) => do
      let range : Lsp.Range := ⟨⟨line, 0⟩, ⟨line, 21⟩⟩
      let actual ← Informal.sourceLinkHref? {} root none (some ("Src" / name)) (some range)
      unless actual == expected do
        throw <| IO.userError s!"{name}: expected {expected}, got {actual}"
    let clean := some (base ++ "/Example.lean#L1")
    check "Example.lean" 0 clean
    unless Informal.Git.lineFragment 1 4 == "#L2-L5" do
      throw <| IO.userError "expected one-based inclusive GitHub lines"
    IO.FS.writeFile (src / "New.lean") text
    check "New.lean" 0 none
    gitIn root #["add", "Src/New.lean"]
    Informal.RuntimeCache.clear
    check "New.lean" 0 none
    check "Example.lean" 0 clean
    IO.FS.writeFile file (text.replace "1" "2")
    Informal.RuntimeCache.clear
    check "Example.lean" 0 none
    IO.FS.writeFile file ("\n\n" ++ text)
    check "Example.lean" 2 none
    gitIn root #["add", "Src/Example.lean"]
    Informal.RuntimeCache.clear
    check "Example.lean" 2 none
    let opts := ({} : Options).set `verso.blueprint.externalCode.sourceLinkTemplate "custom/{relpath}"
    unless (← Informal.sourceLinkHref? opts root none (some "Src/Example.lean") none) ==
        some "custom/Src/Example.lean" do
      throw <| IO.userError "Git check suppressed an explicit template"
    unless (← Informal.RuntimeCache.pinnedUrl? src) == some base do
      throw <| IO.userError "Git check suppressed a directory link"
    IO.FS.writeFile file text
    check "Example.lean" 0 clean
    IO.FS.removeFile file
    check "Example.lean" 0 none
  finally
    Informal.RuntimeCache.clear

end Verso.VersoBlueprintTests.ExternalDeclRender
