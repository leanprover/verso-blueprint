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

end Verso.VersoBlueprintTests.ModuleUserBlueprint.Capture
