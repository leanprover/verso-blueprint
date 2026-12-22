/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

-- Non-module capture/generator boundary importing `module` formalization and
-- `module` chapter files, matching how `*Main.lean` runs `blueprint_render_model%`.
import VersoBlueprintTests.ModuleUserBlueprint.Chapter
import VersoBlueprintTests.ModuleUserBlueprint.Formalization
import VersoBlueprint.RenderModel
import VersoBlueprint.Realizations.Assessment

open Lean Verso Genre Manual Informal Informal.Data
open Verso.VersoBlueprintTests.ModuleUserBlueprint.Formalization

namespace Verso.VersoBlueprintTests.ModuleUserBlueprint.Capture

-- Also reference `Nat.add_assoc` from this non-module file to verify that
-- mixing a `module` chapter's exported snippet with a non-module snippet
-- reconciles cleanly without a cross-module snippet conflict.
#docs (Manual) nonModuleSiblingDoc "Non-Module Sibling Reference" :=
:::::::
:::theorem "mod.user.sibling_core" (lean := "Nat.add_assoc")
Non-module sibling reference to `Nat.add_assoc`.
:::
:::::::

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

private def snippetOf? (decl : Name) : Option VersoBlueprint.DeclSnippet.ManualDeclSnippet := do
  let locatorOf (name : Name) : Option VersoBlueprint.ChunkLocator :=
    (capturedBlueprint.model.externalDeclSnippets.locators.find? (·.1 == name)).map (·.2)
  let lookup := Informal.DeclSnippet.Lookup.ofChunks locatorOf
    capturedBlueprint.model.externalDeclSnippets.chunks
  let locator ← locatorOf decl
  let (_, snippet) ← lookup.resolve? locator
  return snippet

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
    ("inline sorry theorem inside module chapter retains direct proof sorry",
      (inlineThmStatusOf? "mod.user.inline_sorry" `moduleInlineSorry).any fun s =>
        s.isIncomplete && s.hasProofGap && s.containsExplicitSorry),
    ("external ref in module chapter gets capture-time declaration ranges for Nat.add_assoc",
      (externalRefOf? "mod.user.ext_core" ``Nat.add_assoc).any fun r =>
        r.range?.isSome && r.selectionRange?.isSome),
    ("external ref in module chapter gets capture-time declaration ranges for provedThm",
      (externalRefOf? "mod.user.ext_proved" ``provedThm).any fun r =>
        r.range?.isSome && r.selectionRange?.isSome),
    ("Nat.add_assoc snippet refreshed to non-hidden theorem",
      (snippetOf? ``Nat.add_assoc).any fun s =>
        !s.bodyHidden && s.declKind == .«theorem»),
    ("provedThm snippet refreshed to non-hidden theorem with docstring",
      (snippetOf? ``provedThm).any fun s =>
        !s.bodyHidden && s.declKind == .«theorem» && s.docstring?.isSome),
    ("adopted docstring from module formalization is verified and captured",
      (nodeOf? "mod.user.adopted").any fun n =>
        n.adoptedStatement.any (·.decl == ``documentedForAdoption))
  ]
  checks.filterMap fun (name, ok) => if ok then none else some name

end Verso.VersoBlueprintTests.ModuleUserBlueprint.Capture
