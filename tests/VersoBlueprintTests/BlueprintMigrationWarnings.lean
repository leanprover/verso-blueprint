/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint
import VersoBlueprint.Vbp
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.SorryImport.PrivateProvider

open Lean Elab Command
open Verso
open Verso.Genre Manual
open Informal
open Verso.VersoBlueprintTests.Blueprint.Support

namespace VersoBlueprintTests.BlueprintMigrationWarnings

@[blueprint "mig.base"]
theorem baseThm : True := trivial

@[blueprint "mig.baseProp"]
def baseProp : Prop := True

axiom dataAxiom : Nat
axiom propAxiom : True

-- Normal theorem with proofUses does NOT trigger any migration warning.
#guard_msgs (info, warning) in
@[blueprint "mig.normalThm" (proofUses := ["mig.base"])]
theorem normalThm : True := baseThm

-- Normal data definition with proofUses does NOT trigger any migration warning.
#guard_msgs (info, warning) in
@[blueprint "mig.normalDef" (proofUses := ["mig.base"])]
def normalDef : Nat := 1

-- Inferred body dependencies on a proposition definition do NOT trigger the
-- explicit `proofUses` warning (v4.37 puts them on the statement axis).
#guard_msgs (info, warning) in
@[blueprint "mig.derivedProp" (autoDeps := true)]
def derivedProp : Prop := baseProp

-- Statement-only proposition definition with explicit proofUses emits a default-on migration warning.
/--
warning: [v4.37 migration] Label 'mig.propWithProofUses' declares proof-axis dependencies on 'VersoBlueprintTests.BlueprintMigrationWarnings.propWithProofUses', which is statement-only in v4.37 (no proof or implementation role). Move these dependencies to 'uses' on the statement axis.
-/
#guard_msgs (warning) in
@[blueprint "mig.propWithProofUses" (proofUses := ["mig.base"])]
def propWithProofUses : Prop := True

-- The same construct is silenced when opting out.
#guard_msgs (info, warning) in
set_option verso.blueprint.warnRealizationMigration false in
@[blueprint "mig.propWithProofUsesSilenced" (proofUses := ["mig.base"])]
def propWithProofUsesSilenced : Prop := True

-- Inherited docstring on @[blueprint] emits a default-on migration warning.
/-- Original docstring on source declaration. -/
theorem docSource : True := trivial

/--
warning: [v4.37 migration] Label 'mig.inheritedDoc' on 'VersoBlueprintTests.BlueprintMigrationWarnings.inheritedDocThm' relies on an inherited docstring (@[inherit_doc]). In v4.37, bound prose requires an own docstring on 'VersoBlueprintTests.BlueprintMigrationWarnings.inheritedDocThm' (or explicit '(leanDocstring := ...)' adoption on a statement directive).
-/
#guard_msgs (warning) in
@[inherit_doc docSource, blueprint "mig.inheritedDoc"]
theorem inheritedDocThm : True := trivial

-- Own docstring emits no migration warning.
#guard_msgs (info, warning) in
/-- Own docstring on target declaration. -/
@[blueprint "mig.ownDoc"]
theorem ownDocThm : True := trivial

-- Native role classification and imported server-level docstrings.
run_cmd liftCoreM do
  let env ← getEnv
  let checkStmtOnly (decl : Name) (expected : Bool) : CoreM Unit := do
    let some info := env.find? decl | throwError "Missing fixture declaration {decl}"
    let actual ← MigrationWarnings.isStatementOnlyDecl info
    unless actual == expected do
      throwError "isStatementOnlyDecl {decl}: expected {expected}, got {actual}"
  checkStmtOnly ``propWithProofUses true
  checkStmtOnly ``propAxiom true
  checkStmtOnly ``dataAxiom false
  checkStmtOnly ``normalThm false
  checkStmtOnly ``normalDef false
  checkStmtOnly ``PrivateSorryBoundary.completeBridge false
  for importedDecl in #[``List.map, ``Array.map] do
    if ← MigrationWarnings.usesInheritedDocstring importedDecl then
      throwError "Imported direct docstring {importedDecl} was falsely flagged as inherited"
  unless ← MigrationWarnings.usesInheritedDocstring ``inheritedDocThm do
    throwError "Local @[inherit_doc] declaration was not flagged as inherited"
  if ← MigrationWarnings.usesInheritedDocstring ``ownDocThm then
    throwError "Local own docstring declaration was falsely flagged as inherited"

-- Non-round-trippable Lean declaration names are flagged.
/-- info: true -/
#guard_msgs in
#eval show Bool from
  Informal.MigrationWarnings.hasUnsupportedNativeIdentity (Name.mkSimple "foo.bar»") &&
    Informal.MigrationWarnings.hasUnsupportedNativeIdentity .anonymous &&
    !Informal.MigrationWarnings.hasUnsupportedNativeIdentity ``baseThm

-- Directive resolution: forward-compatible `(leanDocstring := ...)` stub warns on
-- statement directives and errors on proof directives; proof directives attaching
-- statement-only declarations warn, while data axioms and body-hidden theorems do not.
private def captureMessages (action : CoreM Unit) : CoreM (Array (MessageSeverity × String)) := do
  let saved ← Core.getMessageLog
  Core.setMessageLog {}
  try
    action
    let logged ← Core.getMessageLog
    let mut out : Array (MessageSeverity × String) := #[]
    for msg in logged.toArray do
      out := out.push (msg.severity, ← msg.data.toString)
    return out
  finally
    Core.setMessageLog saved

run_cmd liftCoreM do
  let stubLabel := Name.mkSimple "mig.stubDoc"
  let stmtMsgs ← captureMessages do
    let _ ← ({
      label := stubLabel
      leanDocstring := some "VersoBlueprintTests.BlueprintMigrationWarnings.docSource"
      externalCode := #[Data.ExternalRef.ofName ``docSource]
    } : Informal.Config).resolveForDirective .theorem false
  unless stmtMsgs.any (fun (sev, txt) =>
      sev == .warning && txt.contains "[v4.37 migration]" && txt.contains "leanDocstring" &&
      txt.contains "statement body is empty") &&
      stmtMsgs.all (fun (sev, _) => sev != .error) do
    throwError "Expected statement leanDocstring stub warning without errors, got: {repr stmtMsgs}"

  let proofStubMsgs ← captureMessages do
    let _ ← ({
      label := stubLabel
      leanDocstring := some "VersoBlueprintTests.BlueprintMigrationWarnings.docSource"
    } : Informal.Config).resolveForDirective .theorem true
  unless proofStubMsgs.any (fun (sev, txt) =>
      sev == .error && txt.contains "'leanDocstring' belongs on a statement directive") do
    throwError "Expected proof leanDocstring error, got: {repr proofStubMsgs}"

  let stmtOnlyProofMsgs ← captureMessages do
    let _ ← ({
      label := stubLabel
      externalCode := #[Data.ExternalRef.ofName ``propWithProofUses]
    } : Informal.Config).resolveForDirective .theorem true
  unless stmtOnlyProofMsgs.any (fun (sev, txt) =>
      sev == .warning && txt.contains "[v4.37 migration]" && txt.contains "statement-only in v4.37") &&
      stmtOnlyProofMsgs.all (fun (sev, _) => sev != .error) do
    throwError "Expected statement-only proof attachment warning, got: {repr stmtOnlyProofMsgs}"

  -- Data axioms and imported body-hidden theorems are NOT statement-only.
  for okDecl in #[``dataAxiom, ``PrivateSorryBoundary.completeBridge] do
    let msgs ← captureMessages do
      let _ ← ({
        label := stubLabel
        externalCode := #[Data.ExternalRef.ofName okDecl]
      } : Informal.Config).resolveForDirective .theorem true
    if msgs.any (fun (_, txt) => txt.contains "statement-only") then
      throwError "Unexpected statement-only warning for {okDecl}: {repr msgs}"

  let silencedMsgs ← withOptions (fun opts => verso.blueprint.warnRealizationMigration.set opts false) do
    captureMessages do
      let _ ← ({
        label := stubLabel
        leanDocstring := some "VersoBlueprintTests.BlueprintMigrationWarnings.docSource"
        externalCode := #[Data.ExternalRef.ofName ``propWithProofUses]
      } : Informal.Config).resolveForDirective .theorem false
  unless silencedMsgs.isEmpty do
    throwError "Expected opt-out option to silence directive migration warnings, got: {repr silencedMsgs}"

-- Whole-site `vbp check` migration warnings (synthetic manifest checks):
-- 1. Positive controls: unknown labels (even when present as an unresolved `uses`
--    row and an `unknownRef = true` graph placeholder), missing decls, theorem-backed
--    -> prose-only edges, conditional `def`-only proof-dep advice, and
--    StatementStatus.mathlib while keeping ok = true.
-- 2. Negative control: bodyless declared target (omitted from previews but carrying
--    resolved target evidence via `href` / non-unknownRef graph node) is NOT flagged
--    as unknown.
/-- info: true -/
#guard_msgs in
#eval show Bool from Id.run do
  let proseOnlyLabel := Name.mkSimple "prose_only"
  let leanBackedLabel := Name.mkSimple "lean_backed"
  let unknownLabel := Name.mkSimple "missing_target"
  let declaredBodylessLabel := Name.mkSimple "declared_bodyless"
  let defProofDepLabel := Name.mkSimple "def_with_proof_dep"
  let mathlibGraph := ({
    nodes := #[
      {
        label := leanBackedLabel
        title := "Lean Backed"
        displayLabel := "Lean Backed"
        visual := { fillcolor := "#fff", color := "#000" }
        statementStatus := .mathlib
      },
      {
        label := declaredBodylessLabel
        title := "Declared Bodyless"
        displayLabel := "Declared Bodyless"
        visual := { fillcolor := "#fff", color := "#000" }
        statementStatus := .blocked
      },
      {
        label := unknownLabel
        title := "missing_target"
        displayLabel := "missing_target"
        visual := { fillcolor := "#fff", color := "#000" }
        statementStatus := .blocked
        warnings := { unknownRef := true }
      }
    ]
  } : Informal.Graph.GraphModel).finish "mig-graph" {}
  let manifest : VersoBlueprint.Vbp.ManifestFile := {
    previews := #[
      {
        key := "informal:prose_only:statement"
        targetKind := .block
        label := proseOnlyLabel
        facet := .statement
        kind := some .definition
        title := "Definition 1"
      },
      {
        key := "informal:lean_backed:statement"
        targetKind := .block
        label := leanBackedLabel
        facet := .statement
        kind := some .theorem
        title := "Theorem 2"
        statementUses := #[
          { label := proseOnlyLabel },
          { label := unknownLabel },
          { label := declaredBodylessLabel }
        ]
        uses := #[
          { label := declaredBodylessLabel, title := "Declared Bodyless", href := some "#declared_bodyless" },
          { label := unknownLabel, title := "missing_target" }
        ]
        codeData := some {
          externalDecls := #[{
            written := `Missing.Decl
            canonical := `Missing.Decl
            kind := .theorem
            present := false
          }]
        }
      },
      {
        key := "informal:def_with_proof_dep:statement"
        targetKind := .block
        label := defProofDepLabel
        facet := .statement
        kind := some .definition
        title := "Definition 3"
        proofUses := #[{ label := proseOnlyLabel }]
        codeData := some {
          externalDecls := #[{
            written := `MyProj.defWithProofDep
            canonical := `MyProj.defWithProofDep
            kind := .definition
            present := true
          }]
        }
      }
    ]
    graphs := #[mathlibGraph]
  }
  let cache : VersoBlueprint.Vbp.HtmlCacheFile := {
    entries := #[
      { key := "informal:prose_only:statement", html := "<p>prose</p>" },
      { key := "informal:lean_backed:statement", html := "<p>lean</p>" },
      { key := "informal:def_with_proof_dep:statement", html := "<p>def</p>" }
    ]
  }
  let persisted : VersoBlueprint.Vbp.PersistedGeneratedData := { manifest, htmlCache := cache }
  let warnings := VersoBlueprint.Vbp.checkMigrationWarnings persisted
  let json := VersoBlueprint.Vbp.checkJson persisted
  let okTrue := (json.getObjValAs? Bool "ok").toOption == some true
  let hasWarningsField := match json.getObjValAs? (Array String) "migrationWarnings" with
    | .ok arr => arr == warnings
    | .error _ => false
  return okTrue && hasWarningsField &&
    warnings.any (·.contains "missing Lean declaration 'Missing.Decl'") &&
    warnings.any (·.contains "unknown dependency label 'missing_target'") &&
    warnings.any (·.contains "informal:lean_backed:statement depends on prose-only node 'prose_only'") &&
    warnings.any (·.contains "StatementStatus.mathlib") &&
    !warnings.any (·.contains "declared_bodyless") &&
    warnings.any (fun w =>
      w.contains "informal:def_with_proof_dep:statement has a proof dependency on prose-only node 'prose_only'" &&
      w.contains "value-level implementation or proof-valued definition") &&
    !warnings.any (·.contains "informal:def_with_proof_dep:statement depends on prose-only node")

-- End-to-end generated-site checks via the real Verso exporter:
-- 1. Unknown vs declared bodyless target with graph absent and present.
-- 2. Theorem vs implementation/proof-valued/proposition `def` proof dependencies
--    on a prose-only lemma.
private def manualImpls : ExtensionImpls := extension_impls%

theorem auditThm : True := trivial
def auditNat : Nat := 37
set_option linter.defProp false in
def auditProof : True := True.intro
def auditProp : Prop := True

set_option doc.verso true in
#docs (Genre.Manual) e2eNoGraphDoc "Migration Warnings E2E (No Graph)" :=
:::::::
:::group "mig.e2e.nograph.sectionOnly"
Group-only container (not a dependency node).
:::

:::theorem "mig.e2e.nograph.bodyless" (parent := "mig.e2e.nograph.sectionOnly")
:::

:::theorem "mig.e2e.nograph.consumer" (uses := "mig.e2e.nograph.bodyless,mig.e2e.nograph.missing,mig.e2e.nograph.sectionOnly")
Consumer depending on one bodyless declared group member, one missing label, and one group-only label.
:::
:::::::

set_option doc.verso true in
#docs (Genre.Manual) e2eWithGraphDoc "Migration Warnings E2E (With Graph)" :=
:::::::
:::group "mig.e2e.graph.sectionOnly"
Group-only container (not a dependency node).
:::

:::theorem "mig.e2e.graph.bodyless" (parent := "mig.e2e.graph.sectionOnly")
:::

:::theorem "mig.e2e.graph.consumer" (uses := "mig.e2e.graph.bodyless,mig.e2e.graph.missing,mig.e2e.graph.sectionOnly")
Consumer depending on one bodyless declared group member, one missing label, and one group-only label.
:::

{blueprint_graph}
:::::::

set_option doc.verso true in
#docs (Genre.Manual) e2eProofDepsDoc "Migration Warnings E2E (Proof Deps)" :=
:::::::
:::lemma_ "mig.e2e.proseLemma"
An informal lemma with no attached Lean declaration.
:::

:::theorem "mig.e2e.thmNode" (lean := "VersoBlueprintTests.BlueprintMigrationWarnings.auditThm")
Theorem node backed by `auditThm`.
:::

:::proof "mig.e2e.thmNode" (uses := "mig.e2e.proseLemma")
Proof using the prose lemma.
:::

:::definition "mig.e2e.natDefNode" (lean := "VersoBlueprintTests.BlueprintMigrationWarnings.auditNat")
Value-level implementation definition backed by `auditNat`.
:::

:::proof "mig.e2e.natDefNode" (uses := "mig.e2e.proseLemma")
Proof note using the prose lemma.
:::

:::definition "mig.e2e.proofDefNode" (lean := "VersoBlueprintTests.BlueprintMigrationWarnings.auditProof")
Proof-valued definition backed by `auditProof`.
:::

:::proof "mig.e2e.proofDefNode" (uses := "mig.e2e.proseLemma")
Proof note using the prose lemma.
:::

:::definition "mig.e2e.propDefNode" (lean := "VersoBlueprintTests.BlueprintMigrationWarnings.auditProp")
Proposition definition backed by `auditProp`.
:::

:::proof "mig.e2e.propDefNode" (uses := "mig.e2e.proseLemma")
Proof note using the prose lemma.
:::
:::::::

/-- info: true -/
#guard_msgs in
#eval show IO Bool from do
  let checkDoc (doc : Doc.VersoDoc Genre.Manual) : IO (Array String) := do
    let files ← buildManualPreviewDataFiles manualImpls doc
    pure <| VersoBlueprint.Vbp.checkMigrationWarnings {
      manifest := files.manifest
      htmlCache := files.htmlCache
    }
  let noGraphWarnings ← checkDoc e2eNoGraphDoc
  let noGraphOk :=
    noGraphWarnings.any (·.contains "unknown dependency label 'mig.e2e.nograph.missing'") &&
    noGraphWarnings.any (·.contains "unknown dependency label 'mig.e2e.nograph.sectionOnly'") &&
    !noGraphWarnings.any (·.contains "mig.e2e.nograph.bodyless")

  let withGraphWarnings ← checkDoc e2eWithGraphDoc
  let withGraphOk :=
    withGraphWarnings.any (·.contains "unknown dependency label 'mig.e2e.graph.missing'") &&
    withGraphWarnings.any (·.contains "unknown dependency label 'mig.e2e.graph.sectionOnly'") &&
    !withGraphWarnings.any (·.contains "mig.e2e.graph.bodyless")

  let proofWarnings ← checkDoc e2eProofDepsDoc
  let thmOk :=
    proofWarnings.any (fun w =>
      w.contains "mig.e2e.thmNode" &&
      w.contains "depends on prose-only node 'mig.e2e.proseLemma'")
  let natDefOk :=
    proofWarnings.any (fun w =>
      w.contains "mig.e2e.natDefNode" &&
      w.contains "has a proof dependency on prose-only node 'mig.e2e.proseLemma'" &&
      w.contains "value-level implementation or proof-valued definition")
  let proofDefOk :=
    proofWarnings.any (fun w =>
      w.contains "mig.e2e.proofDefNode" &&
      w.contains "has a proof dependency on prose-only node 'mig.e2e.proseLemma'" &&
      w.contains "value-level implementation or proof-valued definition")
  let propDefOk :=
    proofWarnings.any (fun w =>
      w.contains "mig.e2e.propDefNode" &&
      w.contains "has a proof dependency on prose-only node 'mig.e2e.proseLemma'" &&
      w.contains "rather than a proposition definition") &&
    !proofWarnings.any (fun w =>
      w.contains "mig.e2e.propDefNode" &&
      w.contains "depends on prose-only node")
  return noGraphOk && withGraphOk && thmOk && natDefOk && proofDefOk && propDefOk

end VersoBlueprintTests.BlueprintMigrationWarnings
