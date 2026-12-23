/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

-- Non-module capture/generator boundary importing `module` formalization,
-- `module` chapter, and an independent plain non-module sibling chapter,
-- matching how `*Main.lean` runs `blueprint_render_model%`.
import VersoBlueprintTests.ModuleUserBlueprint.Chapter
import VersoBlueprintTests.ModuleUserBlueprint.PlainSiblingChapter
import VersoBlueprintTests.ModuleUserBlueprint.Formalization
import VersoBlueprint.RenderModel
import VersoBlueprint.Realizations.Assessment
import VersoBlueprint.PreviewRender

open Lean Verso Genre Manual Informal Informal.Data
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

namespace Verso.VersoBlueprintTests.ModuleUserBlueprint.Capture

def capturedBlueprint : BlueprintDocument :=
  .capture (%doc VersoBlueprintTests.ModuleUserBlueprint.Chapter)

private def nodeOf? (label : String) : Option RenderNode :=
  capturedBlueprint.model.nodes.find? (·.label == Name.mkSimple label)

private def externalCheckOf? (label : String) (decl : Name) : Option ProvedStatus := do
  let node ← nodeOf? label
  let (_, status) ← node.statementExternalChecks.find? (·.1 == decl)
  status

private def externalRefOf? (label : String) (decl : Name) : Option ExternalRef := do
  let node ← nodeOf? label
  node.externalRefs.find? (·.canonical == decl)

private def inlineThmStatusOf? (label : String) (decl : Name) : Option ProvedStatus := do
  let node ← nodeOf? label
  let thm ← node.literateDeclarations.definedTheorems.find? (·.name == decl)
  return thm.provedStatus

private def snippetEntryOf? (decl : Name) :
    Option (VersoBlueprint.DeclSnippet.DenseSubVersoExport × VersoBlueprint.DeclSnippet.ManualDeclSnippet) := do
  let locatorOf (name : Name) : Option VersoBlueprint.ChunkLocator :=
    (capturedBlueprint.model.externalDeclSnippets.locators.find? (·.1 == name)).map (·.2)
  let lookup := Informal.DeclSnippet.Lookup.ofChunks locatorOf
    capturedBlueprint.model.externalDeclSnippets.chunks
  let locator ← locatorOf decl
  lookup.resolve? locator

private def snippetOf? (decl : Name) : Option VersoBlueprint.DeclSnippet.ManualDeclSnippet :=
  (snippetEntryOf? decl).map (·.2)

/-- Verify that every highlighted token for `constName` in the snippet chunk's
dense export table carries a non-empty docstring. -/
private def exportConstTokensHaveDocs (decl : Name) (constName : Name) : Bool :=
  match snippetEntryOf? decl with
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
#eval
  let checks : Array (String × Bool) := #[
    ("mod.user.def is proved",
      externalCheckOf? "mod.user.def" ``hiddenDef == some .proved),
    ("mod.user.exposed_def is proved",
      externalCheckOf? "mod.user.exposed_def" ``exposedDef == some .proved),
    ("mod.user.proved is proved across module boundary",
      externalCheckOf? "mod.user.proved" ``provedThm == some .proved),
    ("mod.user.ext_proved is proved",
      externalCheckOf? "mod.user.ext_proved" ``provedThm == some .proved),
    ("mod.user.ext_core (Nat.add_assoc) is proved",
      externalCheckOf? "mod.user.ext_core" ``Nat.add_assoc == some .proved),
    ("mod.user.sorry reports direct proof sorry",
      (externalCheckOf? "mod.user.sorry" ``sorryThm).any fun s =>
        s.isIncomplete && s.hasProofGap && s.containsExplicitSorry),
    ("mod.user.dep_sorry reports transitive proof sorry",
      (externalCheckOf? "mod.user.dep_sorry" ``depSorryThm).any fun s =>
        s.isIncomplete && s.hasProofGap && s.dependsOnSorry && !s.containsExplicitSorry),
    ("mod.user.axiom is axiomLike",
      (externalCheckOf? "mod.user.axiom" ``userAxiom).any (·.isAxiomLike)),
    ("autoDeps across module boundary infers def dependency for provedThm",
      (nodeOf? "mod.user.proved").any fun n =>
        n.statementUses.any (fun u => u.label == Name.mkSimple "mod.user.def" && u.origin == .automatic)),
    ("autoDeps across module boundary infers proof dependency for depSorryThm",
      (nodeOf? "mod.user.dep_sorry").any fun n =>
        n.proofUses.any (fun u => u.label == Name.mkSimple "mod.user.sorry" && u.origin == .automatic)),
    ("autoDeps on (lean := ...) in module chapter infers def dependency",
      (nodeOf? "mod.user.ext_proved").any fun n =>
        n.statementUses.any (fun u => u.label == Name.mkSimple "mod.user.def" && u.origin == .automatic)),
    ("inline proved theorem inside module chapter gets captured proved status",
      inlineThmStatusOf? "mod.user.inline_proved" `moduleInlineProved == some .proved),
    ("multi-block inline node refreshes second block simp theorem to proved",
      inlineThmStatusOf? "mod.user.inline_multi" `moduleInlineSecondBlock == some .proved),
    ("multi-block LiterateDeclarations.forNames selects second block captured proved status",
      (nodeOf? "mod.user.inline_multi").any fun n =>
        let panelDecls := n.literateDeclarations.forNames #[`moduleInlineSecondBlock]
        panelDecls.definedTheorems.any fun d =>
          d.name == `moduleInlineSecondBlock && d.provedStatus == .proved),
    ("inline sorry theorem inside module chapter retains direct proof sorry",
      (inlineThmStatusOf? "mod.user.inline_sorry" `moduleInlineSorry).any fun s =>
        s.isIncomplete && s.hasProofGap && s.containsExplicitSorry),
    ("inline theorem with indirect sorry stays incomplete (F3.1 / Probe P1)",
      (inlineThmStatusOf? "mod.user.inline_dep_sorry" `moduleInlineDepSorry).any fun s =>
        s.isIncomplete && s.hasProofGap && s.dependsOnSorry && !s.containsExplicitSorry),
    ("external ref in module chapter gets capture-time declaration ranges for Nat.add_assoc",
      (externalRefOf? "mod.user.ext_core" ``Nat.add_assoc).any fun r =>
        r.range?.isSome && r.selectionRange?.isSome),
    ("external ref in module chapter gets capture-time declaration ranges for provedThm",
      (externalRefOf? "mod.user.ext_proved" ``provedThm).any fun r =>
        r.range?.isSome && r.selectionRange?.isSome),
    ("Nat.add_assoc snippet merges module + plain sibling without conflict and refreshes",
      (snippetOf? ``Nat.add_assoc).any fun s =>
        !s.bodyHidden && s.declKind == .«theorem»),
    ("UndocStruct merges module + plain sibling without conflict and restores Nat token docs (Q1 / F3.2)",
      (snippetOf? ``UndocStruct).isSome && exportConstTokensHaveDocs ``UndocStruct ``Nat),
    ("docNatThm (documented theorem in module formalization) restores Nat, +, = popup token docs",
      (snippetOf? ``docNatThm).any (·.docstring?.isSome) &&
        exportConstTokensHaveDocs ``docNatThm ``Nat &&
        exportConstTokensHaveDocs ``docNatThm ``HAdd.hAdd &&
        exportConstTokensHaveDocs ``docNatThm ``Eq),
    ("provedThm snippet captured as non-hidden theorem with docstring",
      (snippetOf? ``provedThm).any fun s =>
        !s.bodyHidden && s.declKind == .«theorem» && s.docstring?.isSome),
    ("adopted docstring from module formalization is verified and captured",
      (nodeOf? "mod.user.adopted").any fun n =>
        n.adoptedStatement.any (·.decl == ``documentedForAdoption))
  ]
  checks.filterMap fun (name, ok) => if ok then none else some name

-- `module` files skip chapter-time snippet capture altogether (writing zero
-- provisional entries into `externalDeclSnippetExt`), so plain sibling entries
-- are preserved without conflict and `module`-only declarations are captured
-- once at capture time by `checkedExternalDeclSnippetStore`.
/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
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
  let moduleOnlyCaptured := (snippetOf? ``provedThm).any fun s =>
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
