/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

-- Non-module capture boundary importing `module` formalization,
-- `module` chapter, and an independent plain non-module sibling chapter,
-- matching how `#blueprint_build` runs `captureRenderModel`.
import VersoBlueprintTests.ModuleUserBlueprint.Chapter
import VersoBlueprintTests.ModuleUserBlueprint.PlainSiblingChapter
import VersoBlueprintTests.ModuleUserBlueprint.Formalization
import VersoBlueprint.RenderModel
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.PreviewRender
import VersoBlueprint.DeclSnippet.Render

open Lean Verso Genre Manual Informal Informal.Data
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

namespace Verso.VersoBlueprintTests.ModuleUserBlueprint.Capture

private def nodeOf? (model : RenderModel) (label : String) : Option RenderNode :=
  model.nodes.find? (·.label == Name.mkSimple label)

private def externalCheckOf? (model : RenderModel) (label : String) (decl : Name) : Option ProvedStatus := do
  let node ← nodeOf? model label
  let (_, status) ← node.statementExternalChecks.find? (·.1 == decl)
  status

private def externalRefOf? (model : RenderModel) (label : String) (decl : Name) : Option ExternalRef := do
  let node ← nodeOf? model label
  node.externalRefs.find? (·.requestName == decl)

private def inlineThmStatusOf? (model : RenderModel) (label : String) (decl : Name) : Option ProvedStatus := do
  let node ← nodeOf? model label
  let thm ← node.literateDeclarations.definedTheorems.find? (·.name == decl)
  return thm.provedStatus

private def snippetEntryOf? (model : RenderModel) (decl : Name) :
    Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet) := do
  let locatorOf (name : Name) : Option VersoBlueprint.ChunkLocator :=
    (model.externalDeclSnippets.locators.find? (·.1 == name)).map (·.2)
  let lookup := Informal.DeclSnippet.Lookup.ofChunks locatorOf
    model.externalDeclSnippets.chunks
  let locator ← locatorOf decl
  lookup.resolve? locator

private def snippetOf? (model : RenderModel) (decl : Name) : Option VersoBlueprint.DeclSnippet.ManualDeclSnippet :=
  (snippetEntryOf? model decl).map (·.2)

/-- Verify that every highlighted token for `constName` in the snippet chunk's
dense export table carries a non-empty docstring. -/
private def exportConstTokensHaveDocs (model : RenderModel) (decl : Name) (constName : Name) : Bool :=
  match snippetEntryOf? model decl with
  | none => false
  | some (exports, _) =>
    let matching := exports.tokens.filter fun tok =>
      match tok.kind with
      | .const name .. => name == constName
      | _ => false
    !matching.isEmpty && matching.all fun tok =>
      match tok.kind with
      | .const _ _ (some doc) _ _ => !doc.trimAscii.toString.isEmpty
      | _ => false

/-- Current M1 gap: `module` chapters do not load imported `.olean.server`
docstrings during chapter elaboration, so imported constant docstrings and
docstring-only tactic hovers (`simp`, `sorry`) are absent in `Highlighted`
ASTs emitted inside `module` chapters. Flip to `true` in M2 once restored. -/
private def moduleChapterHasImportedHoverDocs : Bool := false

private structure CollectedHighlights where
  labelledBlocks : Array SubVerso.Highlighting.Highlighted := #[]
  plainBlocks : Array SubVerso.Highlighting.Highlighted := #[]
  inlineLeanRoles : Array SubVerso.Highlighting.Highlighted := #[]
  inlineNameRoles : Array SubVerso.Highlighting.Highlighted := #[]

private def decodeHighlightedBlockData? (data : Json) : Option SubVerso.Highlighting.Highlighted :=
  match data with
  | .arr xs => xs[0]?.bind fun hlJson => (fromJson? (α := SubVerso.Highlighting.Highlighted) hlJson).toOption
  | _ => none

private partial def collectInlineHighlights
    (acc : CollectedHighlights) (inl : Verso.Doc.Inline Verso.Genre.Manual) : CollectedHighlights :=
  match inl with
  | .emph xs | .bold xs | .link xs _ | .footnote _ xs | .concat xs =>
    xs.foldl collectInlineHighlights acc
  | .other ext xs =>
    let acc :=
      if ext.name == ``Verso.Genre.Manual.InlineLean.Inline.lean then
        match decodeHighlightedBlockData? ext.data with
        | some hl => { acc with inlineLeanRoles := acc.inlineLeanRoles.push hl }
        | none => acc
      else if ext.name == ``Verso.Genre.Manual.InlineLean.Inline.name then
        match (fromJson? (α := SubVerso.Highlighting.Highlighted) ext.data).toOption with
        | some hl => { acc with inlineNameRoles := acc.inlineNameRoles.push hl }
        | none => acc
      else
        acc
    xs.foldl collectInlineHighlights acc
  | .text _ | .linebreak _ | .code _ | .math _ _ | .image _ _ => acc

private partial def collectBlockHighlights
    (acc : CollectedHighlights) (blk : Verso.Doc.Block Verso.Genre.Manual) : CollectedHighlights :=
  match blk with
  | .para xs => xs.foldl collectInlineHighlights acc
  | .ul items | .ol _ items =>
    items.foldl (fun a item => item.contents.foldl collectBlockHighlights a) acc
  | .dl items =>
    items.foldl (fun a item =>
      let a := item.term.foldl collectInlineHighlights a
      item.desc.foldl collectBlockHighlights a) acc
  | .blockquote xs | .concat xs => xs.foldl collectBlockHighlights acc
  | .other ext xs =>
    if ext.name == ``Informal.Block.informalCode then
      xs.foldl (fun a child =>
        match child with
        | .other inner _ =>
          if inner.name == ``Verso.Genre.Manual.InlineLean.Block.lean then
            match decodeHighlightedBlockData? inner.data with
            | some hl => { a with labelledBlocks := a.labelledBlocks.push hl }
            | none => a
          else
            collectBlockHighlights a child
        | _ => collectBlockHighlights a child) acc
    else if ext.name == ``Verso.Genre.Manual.InlineLean.Block.lean then
      match decodeHighlightedBlockData? ext.data with
      | some hl => { acc with plainBlocks := acc.plainBlocks.push hl }
      | none => acc
    else
      xs.foldl collectBlockHighlights acc
  | .code _ => acc

private partial def collectPartHighlights
    (acc : CollectedHighlights) (part : Verso.Doc.Part Verso.Genre.Manual) : CollectedHighlights :=
  let acc := part.content.foldl collectBlockHighlights acc
  part.subParts.foldl collectPartHighlights acc

private partial def collectTokens :
    SubVerso.Highlighting.Highlighted → Array SubVerso.Highlighting.Token
  | .token tok => #[tok]
  | .seq xs => xs.flatMap collectTokens
  | .span _ hl | .tactics _ _ _ hl => collectTokens hl
  | .text _ | .point _ _ | .unparsed _ => #[]

private def constTokens (hls : Array SubVerso.Highlighting.Highlighted) (decl : Name) :
    Array SubVerso.Highlighting.Token :=
  (hls.flatMap collectTokens).filter fun tok =>
    match tok.kind with
    | .const name .. => name == decl
    | _ => false

private def hasConstTypeHover (hls : Array SubVerso.Highlighting.Highlighted) (decl : Name) : Bool :=
  let toks := constTokens hls decl
  !toks.isEmpty && toks.all fun tok =>
    match tok.kind with
    | .const _ sig _ _ _ => !sig.trimAscii.toString.isEmpty
    | _ => false

private def hasConstDocHover (hls : Array SubVerso.Highlighting.Highlighted) (decl : Name) : Bool :=
  let toks := constTokens hls decl
  !toks.isEmpty && toks.all fun tok =>
    match tok.kind with
    | .const _ _ (some doc) _ _ => !doc.trimAscii.toString.isEmpty
    | _ => false

private def keywordTokens (hls : Array SubVerso.Highlighting.Highlighted) (atom : String) :
    Array SubVerso.Highlighting.Token :=
  (hls.flatMap collectTokens).filter fun tok =>
    tok.content == atom &&
    match tok.kind with
    | .keyword .. => true
    | _ => false

private def hasKeywordDocHover (hls : Array SubVerso.Highlighting.Highlighted) (atom : String) : Bool :=
  let toks := keywordTokens hls atom
  !toks.isEmpty && toks.all fun tok =>
    match tok.kind with
    | .keyword _ _ (some doc) => !doc.trimAscii.toString.isEmpty
    | _ => false

private def highlightHtmlCtx : Verso.Code.HighlightHtmlM.Context Verso.Genre.Manual := {
  linkTargets := {}
  traverseContext := {}
  definitionIds := {}
  options := {}
}

private def renderHighlightsAndHovers (hls : Array SubVerso.Highlighting.Highlighted) :
    String × Array String := Id.run do
  let mut htmlOut := ""
  let mut hoverState : Verso.Code.Hover.State Verso.Output.Html := {}
  for hl in hls do
    let (html, nextState) := ((hl.toHtml (g := Verso.Genre.Manual)).run highlightHtmlCtx).run hoverState
    htmlOut := htmlOut ++ html.render
    hoverState := nextState
  let payloads := hoverState.dedup.contentId.toArray.map (·.2.render)
  return (htmlOut, payloads)

private def keywordEmitsRenderedHover (hls : Array SubVerso.Highlighting.Highlighted) (atom : String) : Bool :=
  let toks := keywordTokens hls atom
  !toks.isEmpty && toks.all fun tok =>
    let (html, _) :=
      (((SubVerso.Highlighting.Highlighted.token tok).toHtml (g := Verso.Genre.Manual)).run highlightHtmlCtx).run {}
    (html.render.splitOn "data-verso-hover=").length > 1

private def hasSubstr (haystack needle : String) : Bool :=
  (haystack.splitOn needle).length > 1

/-- info: #[] -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM (Array String) from do
  let model ← Informal.captureRenderModel none
  let checks : Array (String × Bool) := #[
    ("mod.user.def is proved",
      externalCheckOf? model "mod.user.def" ``hiddenDef == some .proved),
    ("mod.user.exposed_def is proved",
      externalCheckOf? model "mod.user.exposed_def" ``exposedDef == some .proved),
    ("mod.user.proved is proved across module boundary",
      externalCheckOf? model "mod.user.proved" ``provedThm == some .proved),
    ("mod.user.ext_proved is proved",
      externalCheckOf? model "mod.user.ext_proved" ``provedThm == some .proved),
    ("mod.user.ext_core (Nat.add_assoc) is proved",
      externalCheckOf? model "mod.user.ext_core" ``Nat.add_assoc == some .proved),
    ("mod.user.sorry reports direct proof sorry",
      (externalCheckOf? model "mod.user.sorry" ``sorryThm).any fun s =>
        s.isIncomplete && s.hasProofGap && s.containsExplicitSorry),
    ("mod.user.dep_sorry reports transitive proof sorry",
      (externalCheckOf? model "mod.user.dep_sorry" ``depSorryThm).any fun s =>
        s.isIncomplete && s.hasProofGap && s.dependsOnSorry && !s.containsExplicitSorry),
    ("mod.user.axiom is axiomLike",
      (externalCheckOf? model "mod.user.axiom" ``userAxiom).any (·.isAxiomLike)),
    ("autoDeps across module boundary infers def dependency for provedThm",
      (nodeOf? model "mod.user.proved").any fun n =>
        n.statementUses.any (fun u => u.label == Name.mkSimple "mod.user.def" && u.origin == .automatic)),
    ("autoDeps across module boundary infers proof dependency for depSorryThm",
      (nodeOf? model "mod.user.dep_sorry").any fun n =>
        n.proofUses.any (fun u => u.label == Name.mkSimple "mod.user.sorry" && u.origin == .automatic)),
    ("autoDeps on (lean := ...) in module chapter infers def dependency",
      (nodeOf? model "mod.user.ext_proved").any fun n =>
        n.statementUses.any (fun u => u.label == Name.mkSimple "mod.user.def" && u.origin == .automatic)),
    ("inline proved theorem inside module chapter gets captured proved status",
      inlineThmStatusOf? model "mod.user.inline_proved" `moduleInlineProved == some .proved),
    ("multi-block inline node refreshes second block simp theorem to proved",
      inlineThmStatusOf? model "mod.user.inline_multi" `moduleInlineSecondBlock == some .proved),
    ("multi-block LiterateDeclarations.forNames selects second block captured proved status",
      (nodeOf? model "mod.user.inline_multi").any fun n =>
        let panelDecls := n.literateDeclarations.forNames #[`moduleInlineSecondBlock]
        panelDecls.definedTheorems.any fun d =>
          d.name == `moduleInlineSecondBlock && d.provedStatus == .proved),
    ("inline sorry theorem inside module chapter retains direct proof sorry",
      (inlineThmStatusOf? model "mod.user.inline_sorry" `moduleInlineSorry).any fun s =>
        s.isIncomplete && s.hasProofGap && s.containsExplicitSorry),
    ("inline theorem with indirect sorry stays incomplete (F3.1 / Probe P1)",
      (inlineThmStatusOf? model "mod.user.inline_dep_sorry" `moduleInlineDepSorry).any fun s =>
        s.isIncomplete && s.hasProofGap && s.dependsOnSorry && !s.containsExplicitSorry),
    ("external ref in module chapter gets capture-time declaration ranges for Nat.add_assoc",
      (externalRefOf? model "mod.user.ext_core" ``Nat.add_assoc).any fun r =>
        r.range?.isSome && r.selectionRange?.isSome),
    ("external ref in module chapter gets capture-time declaration ranges for provedThm",
      (externalRefOf? model "mod.user.ext_proved" ``provedThm).any fun r =>
        r.range?.isSome && r.selectionRange?.isSome),
    ("Nat.add_assoc snippet merges module + plain sibling without conflict and refreshes",
      (snippetOf? model ``Nat.add_assoc).any fun s =>
        !s.bodyHidden && s.declKind == .«theorem»),
    ("UndocStruct merges module + plain sibling without conflict and restores Nat token docs (Q1 / F3.2)",
      (snippetOf? model ``UndocStruct).isSome && exportConstTokensHaveDocs model ``UndocStruct ``Nat),
    ("docNatThm (documented theorem in module formalization) restores Nat, +, = popup token docs",
      (snippetOf? model ``docNatThm).any (·.docstring?.isSome) &&
        exportConstTokensHaveDocs model ``docNatThm ``Nat &&
        exportConstTokensHaveDocs model ``docNatThm ``HAdd.hAdd &&
        exportConstTokensHaveDocs model ``docNatThm ``Eq),
    ("provedThm snippet captured as non-hidden theorem with docstring",
      (snippetOf? model ``provedThm).any fun s =>
        !s.bodyHidden && s.declKind == .«theorem» && s.docstring?.isSome),
    ("adopted docstring from module formalization is verified and captured",
      (nodeOf? model "mod.user.adopted").any fun n =>
        n.adoptedStatement.any (·.decl == ``documentedForAdoption))
  ]
  return checks.filterMap fun (name, ok) => if ok then none else some name

-- `module` files skip chapter-time snippet capture altogether (writing zero
-- provisional entries into `externalDeclSnippetExt`), so plain sibling entries
-- are preserved without conflict and `module`-only declarations are captured
-- once at capture time by `checkedExternalDeclSnippetStore`.
/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let env ← getEnv
  let snippetState := Informal.externalDeclSnippetExt.getState env
  let noModuleContributors := snippetState.groups.toArray.all fun (_, buckets) =>
    buckets.all fun (_, mods) =>
      !mods.contains `VersoBlueprintTests.ModuleUserBlueprint.Chapter &&
      !mods.contains `VersoBlueprintTests.ModuleUserBlueprint.Formalization
  let plainSiblingCached :=
    (snippetState.groups.get? ``Nat.add_assoc).any fun buckets =>
      buckets.size == 1 &&
      buckets[0]!.2.contains `VersoBlueprintTests.ModuleUserBlueprint.PlainSiblingChapter
  let moduleOnlyDeferred := (snippetState.groups.get? ``provedThm).isNone
  let moduleOnlyCaptured := (snippetOf? model ``provedThm).any fun s =>
    !s.bodyHidden && s.declKind == .«theorem» && s.docstring?.isSome
  pure (noModuleContributors && plainSiblingCached && moduleOnlyDeferred && moduleOnlyCaptured &&
    snippetState.conflicts.isEmpty)

-- F3.3 / F2 unit test table for `ProvedStatus.preserveDirectRefCounts`.
private def directProofSorry (refs? : Option Nat) : ProvedStatus :=
  .incomplete { knownSorry := #[{ location := .proof, refs?, origin := .direct }] }

private def indirectProofSorry : ProvedStatus :=
  .incomplete { knownSorry := #[{ location := .proof, origin := .dependency }] }

private def unverifiedProof : ProvedStatus :=
  .incomplete { unverified := #[{ location := .proof, declaration := `of_eq_true, reason := .bodyUnavailable }] }

#guard ProvedStatus.preserveDirectRefCounts .proved .proved == .proved
#guard ProvedStatus.preserveDirectRefCounts .proved .missing == .proved
#guard ProvedStatus.preserveDirectRefCounts .proved .axiomLike == .proved
#guard ProvedStatus.preserveDirectRefCounts .proved (directProofSorry (some 2)) == directProofSorry (some 2)
#guard ProvedStatus.preserveDirectRefCounts .proved indirectProofSorry == .proved
#guard ProvedStatus.preserveDirectRefCounts .proved unverifiedProof == .proved
#guard ProvedStatus.preserveDirectRefCounts .missing (directProofSorry (some 1)) == .missing
#guard ProvedStatus.preserveDirectRefCounts .axiomLike (directProofSorry (some 1)) == .axiomLike
#guard ProvedStatus.preserveDirectRefCounts (directProofSorry none) (directProofSorry (some 3)) ==
  directProofSorry (some 3)
#guard (ProvedStatus.preserveDirectRefCounts unverifiedProof (directProofSorry (some 2))).containsExplicitSorry
#guard
  match ProvedStatus.preserveDirectRefCounts unverifiedProof (directProofSorry (some 2)) with
  | .incomplete info =>
    info.knownSorry.any (fun s => s.origin == .direct && s.location == .proof && s.refs? == some 2) &&
    !info.unverified.isEmpty
  | _ => false

-- M1 hover-docstring regression fixture: compares `module` `Chapter.lean`
-- side-by-side against non-module `PlainSiblingChapter.lean` across all four
-- authoring forms (labelled ```` ```lean "label" ````, plain ```` ```InlineLean.lean ````,
-- `{InlineLean.lean}`, and `{InlineLean.name}`) plus capture-time external
-- declaration popups.
/-- info: #[] -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM (Array String) from do
  let model ← Informal.captureRenderModel none
  let modHl := collectPartHighlights {} (%doc VersoBlueprintTests.ModuleUserBlueprint.Chapter)
  let plainHl := collectPartHighlights {} PlainSiblingChapter.plainSiblingDoc.toPart
  let (modNameHtml, modNameHovers) := renderHighlightsAndHovers modHl.inlineNameRoles
  let (_, plainNameHovers) := renderHighlightsAndHovers plainHl.inlineNameRoles
  let provedPopupHtml :=
    match snippetEntryOf? model ``provedThm with
    | some (exports, snippet) => (Informal.DeclSnippet.renderDeclSnippetSelfContained exports snippet).render
    | none => ""
  let checks : Array (String × Bool) := #[
    -- 1. Non-module control proves extraction & target constants have real hover docstrings.
    ("control: plain labelled block has type+doc hovers for Nat, hiddenDef, provedThm",
      hasConstTypeHover plainHl.labelledBlocks ``Nat &&
      hasConstDocHover plainHl.labelledBlocks ``Nat &&
      hasConstTypeHover plainHl.labelledBlocks ``hiddenDef &&
      hasConstDocHover plainHl.labelledBlocks ``hiddenDef &&
      hasConstTypeHover plainHl.labelledBlocks ``provedThm &&
      hasConstDocHover plainHl.labelledBlocks ``provedThm),
    ("control: plain labelled block has tactic keyword doc hovers for simp and sorry",
      hasKeywordDocHover plainHl.labelledBlocks "simp" &&
      keywordEmitsRenderedHover plainHl.labelledBlocks "simp" &&
      hasKeywordDocHover plainHl.labelledBlocks "sorry" &&
      keywordEmitsRenderedHover plainHl.labelledBlocks "sorry"),
    ("control: plain InlineLean.lean block has type+doc hovers and simp hover",
      hasConstTypeHover plainHl.plainBlocks ``Nat &&
      hasConstDocHover plainHl.plainBlocks ``Nat &&
      hasConstTypeHover plainHl.plainBlocks ``provedThm &&
      hasConstDocHover plainHl.plainBlocks ``provedThm &&
      hasKeywordDocHover plainHl.plainBlocks "simp"),
    ("control: plain InlineLean.lean and InlineLean.name roles have type+doc hovers",
      hasConstTypeHover plainHl.inlineLeanRoles ``provedThm &&
      hasConstDocHover plainHl.inlineLeanRoles ``provedThm &&
      hasConstTypeHover plainHl.inlineLeanRoles ``Nat &&
      hasConstDocHover plainHl.inlineLeanRoles ``Nat &&
      hasConstTypeHover plainHl.inlineNameRoles ``provedThm &&
      hasConstDocHover plainHl.inlineNameRoles ``provedThm &&
      hasConstTypeHover plainHl.inlineNameRoles ``Nat &&
      hasConstDocHover plainHl.inlineNameRoles ``Nat &&
      plainNameHovers.any (fun h => hasSubstr h "class=\"docstring\"")),
    -- 2. `module` chapter retains type hovers across all four authoring forms.
    ("module: labelled blocks retain type hovers for Nat and sorryThm",
      hasConstTypeHover modHl.labelledBlocks ``Nat &&
      hasConstTypeHover modHl.labelledBlocks ``sorryThm),
    ("module: plain InlineLean.lean block retains type hovers for Nat, hiddenDef, provedThm",
      hasConstTypeHover modHl.plainBlocks ``Nat &&
      hasConstTypeHover modHl.plainBlocks ``hiddenDef &&
      hasConstTypeHover modHl.plainBlocks ``provedThm),
    ("module: InlineLean.lean and InlineLean.name roles retain type hovers and emit HTML hovers",
      hasConstTypeHover modHl.inlineLeanRoles ``provedThm &&
      hasConstTypeHover modHl.inlineLeanRoles ``Nat &&
      hasConstTypeHover modHl.inlineNameRoles ``provedThm &&
      hasConstTypeHover modHl.inlineNameRoles ``Nat &&
      hasSubstr modNameHtml "data-verso-hover=" &&
      modNameHovers.any (fun h => hasSubstr h "<code>")),
    -- 3. Capture-time external declaration popups retain imported hover docstrings.
    ("capture: provedThm external popup retains imported hover docstrings for hiddenDef and Nat",
      exportConstTokensHaveDocs model ``provedThm ``hiddenDef &&
      exportConstTokensHaveDocs model ``provedThm ``Nat &&
      hasSubstr provedPopupHtml "class=\"docstring\"" &&
      hasSubstr provedPopupHtml "Non-exposed helper definition"),
    -- 4. M1 gap lock (flips cleanly to `true` in M2 via `moduleChapterHasImportedHoverDocs`).
    ("module: labelled block imported docstrings match M1/M2 expectation",
      hasConstDocHover modHl.labelledBlocks ``Nat == moduleChapterHasImportedHoverDocs &&
      hasConstDocHover modHl.labelledBlocks ``sorryThm == moduleChapterHasImportedHoverDocs),
    ("module: labelled block tactic keyword hovers (simp, sorry) match M1/M2 expectation",
      hasKeywordDocHover modHl.labelledBlocks "simp" == moduleChapterHasImportedHoverDocs &&
      keywordEmitsRenderedHover modHl.labelledBlocks "simp" == moduleChapterHasImportedHoverDocs &&
      hasKeywordDocHover modHl.labelledBlocks "sorry" == moduleChapterHasImportedHoverDocs &&
      keywordEmitsRenderedHover modHl.labelledBlocks "sorry" == moduleChapterHasImportedHoverDocs),
    ("module: plain InlineLean.lean block imported docstrings and simp hover match M1/M2 expectation",
      hasConstDocHover modHl.plainBlocks ``Nat == moduleChapterHasImportedHoverDocs &&
      hasConstDocHover modHl.plainBlocks ``provedThm == moduleChapterHasImportedHoverDocs &&
      hasKeywordDocHover modHl.plainBlocks "simp" == moduleChapterHasImportedHoverDocs),
    ("module: InlineLean.lean and InlineLean.name imported docstrings match M1/M2 expectation",
      hasConstDocHover modHl.inlineLeanRoles ``provedThm == moduleChapterHasImportedHoverDocs &&
      hasConstDocHover modHl.inlineLeanRoles ``Nat == moduleChapterHasImportedHoverDocs &&
      hasConstDocHover modHl.inlineNameRoles ``provedThm == moduleChapterHasImportedHoverDocs &&
      hasConstDocHover modHl.inlineNameRoles ``Nat == moduleChapterHasImportedHoverDocs &&
      modNameHovers.any (fun h => hasSubstr h "class=\"docstring\"") == moduleChapterHasImportedHoverDocs)
  ]
  return checks.filterMap fun (name, ok) => if ok then none else some name

end Verso.VersoBlueprintTests.ModuleUserBlueprint.Capture
