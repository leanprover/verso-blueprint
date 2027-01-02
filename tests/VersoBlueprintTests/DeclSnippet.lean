/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import Lean.Linter.PersistentLintLog
import VersoBlueprint
import VersoBlueprint.DeclSnippet
import VersoBlueprintTests.Blueprint.Support
import VersoBlueprintTests.SorryImport.Provider

namespace Verso.VersoBlueprintTests.DeclSnippet

open Lean Meta
open VersoBlueprint.DeclSnippet

namespace Fixtures

/-- Simple definition. -/
def sampleDef : Nat := 0

/-- Simple abbreviation. -/
abbrev sampleAbbrev : Nat := sampleDef

/-- Unsafe definition. -/
unsafe def sampleUnsafeDef : Nat := sampleDef + 1

/-- Noncomputable definition. -/
noncomputable def sampleNoncomputable (h : ∃ n : Nat, n = 0) : Nat :=
  Classical.choose h

/-- Base structure for inheritance testing. -/
structure BasePoint where
  /-- Horizontal coordinate. -/
  x : Nat

/-- Extended structure with parent and inherited field. -/
structure LabeledPoint extends BasePoint where
  /-- Vertical coordinate. -/
  y : Nat

/-- Typeclass with one method. -/
class MeasurableTag (α : Type) where
  /-- Numeric weight of a value. -/
  weight : α → Nat

/-- Inductive type with documented constructors. -/
inductive Stage where
  /-- Initial stage. -/
  | start
  /-- Step stage. -/
  | step (n : Nat)

structure UndocumentedParent where
  baseVal : Nat

structure UndocumentedChild extends UndocumentedParent where
  extraVal : Nat

class UndocumentedClass (α : Type) where
  measure : α → Nat

inductive UndocumentedChoice where
  | left (n : Nat)
  | right

/--
# Theorem with $x \le y$ and `code`

Given $x + y = y + x$ and

$$x + 0 = x$$

| Input | Output |
| --- | --- |
| `x` | $x$ |
-/
theorem sampleRichTheorem (x y : Nat) (h : x ≤ y) : x + 0 = x ∧ x ≤ y := by
  exact ⟨Nat.add_zero x, h⟩

end Fixtures

open Verso.VersoBlueprintTests.Blueprint.Support (hasSubstr exportExternalStatement collectHtmlElements)

private def checkPayloadRoundTrip (label : String) (payload : ManualDeclPayload) : MetaM Unit := do
  -- Chapter payloads are persisted with Lean's native instances.
  let raw := (Lean.toJson payload).compress
  if hasSubstr raw "data-bp-external-hover" then
    throwError "{label}: leaked hover marker into JSON"
  if hasSubstr raw "<div" || hasSubstr raw "<span" then
    throwError "{label}: leaked renderer HTML tags into JSON"
  let .ok parsed := Json.parse raw
    | throwError "{label}: invalid Lean.Json output"
  let .ok (decoded : ManualDeclPayload) := Lean.fromJson? parsed
    | throwError "{label}: ManualDeclPayload FromJson failed"
  unless decoded == payload do
    throwError "{label}: ManualDeclPayload JSON round-trip mismatch"
  if let .error err := validateManualPayload decoded then
    throwError "{label}: validateManualPayload failed: {err}"

private def checkChunkRoundTrip (label : String) (chunk : ManualDeclChunk) : MetaM Unit := do
  let raw := (Lean.toJson chunk).compress
  if hasSubstr raw "data-bp-external-hover" then
    throwError "{label}: leaked hover marker into JSON"
  if hasSubstr raw "<div" || hasSubstr raw "<span" then
    throwError "{label}: leaked renderer HTML tags into JSON"
  let .ok parsed := Json.parse raw
    | throwError "{label}: invalid Lean.Json output"
  let .ok (decoded : ManualDeclChunk) := Lean.fromJson? parsed
    | throwError "{label}: ManualDeclChunk FromJson failed"
  unless decoded == chunk do
    throwError "{label}: ManualDeclChunk JSON round-trip mismatch"
  if let .error err := validateManualChunk decoded then
    throwError "{label}: validateManualChunk failed: {err}"
  let virRaw := encodeDeclChunk chunk
  let .ok restored := Json.parse virRaw >>= readDeclChunk
    | throwError "{label}: could not read the published VIR declaration chunk"
  unless restored == chunk && encodeDeclChunk restored == virRaw do
    throwError "{label}: native VIR declaration chunk round trip changed the data"
  if let .error err := validateManualChunk restored then
    throwError "{label}: invalid restored VIR chunk: {err}"

open Informal.TraversalIndex.ExternalDeclSnippets in
private def checkTraversalRoundTrip (store : Informal.DeclSnippet.RenderExternalDeclSnippets) :
    MetaM Unit := do
  -- Make the supplied order distinguishable from JSON object key order.
  let store := { store with chunks := store.chunks.reverse }
  let state := install (Verso.Genre.Manual.TraverseState.initialize {}) store
  let .ok resumed := fromJson? (α := Verso.Genre.Manual.TraverseState) (toJson state)
    | throwError "Could not restore Manual traversal state"
  unless store.chunks.size > 1 && loadChunks resumed == store.chunks do
    throwError "Traversal changed the order or contents of the declaration chunks"
  let cleared := install resumed {}
  unless (loadChunks cleared).isEmpty do
    throwError "Installing an empty model retained declaration chunks"
  for (name, loc) in store.locators do
    unless lookupLocator? resumed name == some loc && (lookupSnippet? resumed name).isSome do
      throwError "Traversal lost the declaration lookup for {name}"
    if hasSnippet cleared name || (lookupSnippet? cleared name).isSome then
      throwError "Installing an empty model retained {name}"

private def declSnippetProducerTests : MetaM Unit := do
  let env ← getEnv
  let captureOne (decl : Name) : MetaM (ManualDeclPayload × ManualDeclSnippet) := do
    let some cinfo := env.find? decl | throwError "missing decl {decl}"
    let .ok payload ← Informal.DeclSnippet.captureDeclPayload decl cinfo
      | throwError "captureDeclPayload failed for {decl}"
    checkPayloadRoundTrip decl.toString payload
    return (payload, payload.snippet)

  -- 1. Abbrev, unsafe def, noncomputable def
  let (abbrevPayload, abbrevSnip) ← captureOne ``Fixtures.sampleAbbrev
  unless abbrevSnip.declKind == .«abbrev» && !abbrevSnip.bodyHidden do
    throwError "unexpected abbrev snippet: {repr abbrevSnip.declKind}"

  let (_, unsafeSnip) ← captureOne ``Fixtures.sampleUnsafeDef
  unless unsafeSnip.declKind == .«def» && unsafeSnip.modifiers.contains .«unsafe» do
    throwError "unexpected unsafe snippet modifiers: {repr unsafeSnip.modifiers}"

  let (_, noncompSnip) ← captureOne ``Fixtures.sampleNoncomputable
  unless noncompSnip.modifiers.contains .«noncomputable» do
    throwError "expected noncomputable modifier: {repr noncompSnip.modifiers}"

  -- 2. Rich Markdown theorem lowered directly to Verso Manual blocks (incl. Inline.bpMath)
  let (thmPayload, thmSnip) ← captureOne ``Fixtures.sampleRichTheorem
  unless thmSnip.declKind == .«theorem» && thmSnip.docstring?.isSome do
    throwError "expected theorem with Verso Manual docstring blocks"
  let thmJson := (Lean.toJson thmPayload).compress
  unless hasSubstr thmJson "Inline.bpMath" && hasSubstr thmJson "x + 0 = x" do
    throwError "expected Verso Manual Inline.bpMath blocks in theorem payload"

  -- 3. Structure with `extends` (parents + fields + inheritedFrom + resolved projection docstring)
  let (ptPayload, ptSnip) ← captureOne ``Fixtures.LabeledPoint
  unless ptSnip.declKind == .«structure» do
    throwError "expected structure kind for LabeledPoint"
  unless ptSnip.sections.any (fun s => s.kind == .parents && !s.parents.isEmpty) do
    throwError "expected non-empty parents section on LabeledPoint"
  let some fieldsSec := ptSnip.sections.find? (·.kind == .fields)
    | throwError "missing fields section on LabeledPoint"
  unless fieldsSec.members.any (fun m => m.name.endsWith ".x" && !m.inheritedFrom.isEmpty && m.docstring?.isSome) do
    throwError "expected inheritedFrom + docstring on resolved LabeledPoint.x"
  unless fieldsSec.members.any (fun m => m.name.endsWith ".y" && m.docstring?.isSome) do
    throwError "expected docstring on LabeledPoint.y"

  -- 4. Class with Methods section
  let (clsPayload, clsSnip) ← captureOne ``Fixtures.MeasurableTag
  unless clsSnip.declKind == .«class» && clsSnip.sections.any (·.kind == .methods) do
    throwError "expected class with methods section"

  -- 5. Inductive with relative constructor signatures and cross-module determinism
  let (stageOutside, stageSnip) ← captureOne ``Fixtures.Stage
  unless stageSnip.declKind == .«inductive» && stageSnip.sections.any (·.kind == .constructors) do
    throwError "expected inductive with constructors section"
  let some stageInfo := env.find? ``Fixtures.Stage | throwError "missing Stage"
  let .ok stageOpened ←
    withTheReader Core.Context
      (fun ctx => { ctx with openDecls := [.simple `Verso.VersoBlueprintTests.DeclSnippet.Fixtures []] }) <|
    withOptions (fun opts => opts.setBool `pp.universes true) <|
      Informal.DeclSnippet.captureDeclPayload ``Fixtures.Stage stageInfo
    | throwError "capture Stage under open/pp failed"
  unless stageOutside == stageOpened do
    throwError "Stage DeclPayload is not invariant under chapter-local open/pp options"

  -- 6. signatureNarrow? omitted when equal to signatureWide, present when wrapped
  let (_, zeroSnip) ← captureOne ``Nat.zero
  unless zeroSnip.signatureNarrow?.isNone do
    throwError "expected short signature (Nat.zero) to omit redundant signatureNarrow?"
  let (defPayload, defSnip) ← captureOne ``Fixtures.sampleDef
  unless defSnip.signatureNarrow?.isSome && defSnip.signatureNarrow? != some defSnip.signatureWide do
    throwError "expected wrapped signature to populate distinct signatureNarrow?"

  -- 7. Exported body-hidden theorem/def recovery (#549 `.axiomInfo`) vs genuine axiom
  for (importedName, expectedKind, expectedHidden) in #[
      (``sorryImportComplete, DeclKind.«theorem», true),
      (``sorryImportCompleteDef, DeclKind.«def», true),
      (``sorryImportAxiom, DeclKind.«axiom», false)] do
    let some importedInfo := env.find? importedName
      | throwError "missing imported fixture {importedName}"
    let exportedView : ConstantInfo :=
      .axiomInfo {
        name := importedName
        levelParams := importedInfo.levelParams
        type := importedInfo.type
        isUnsafe := false
      }
    let .ok exportedPayload ← Informal.DeclSnippet.captureDeclPayload importedName exportedView
      | throwError "captureDeclPayload failed for exported {importedName}"
    checkPayloadRoundTrip s!"exported:{importedName}" exportedPayload
    let importedSnip := exportedPayload.snippet
    unless importedSnip.bodyHidden == expectedHidden do
      throwError "expected bodyHidden={expectedHidden} on {importedName}, got {importedSnip.bodyHidden}"
    if expectedHidden then
      unless importedSnip.originalKind? == some expectedKind do
        throwError "expected originalKind?={repr expectedKind} on {importedName}, got {repr importedSnip.originalKind?}"
    else
      unless importedSnip.declKind == .«axiom» do
        throwError "expected declKind=.axiom on {importedName}"

  -- 8. Multi-declaration `DeclChunk` shares one deduplicated `DenseSubVersoExport`
  let payloads := #[
    (``Fixtures.sampleDef, defPayload),
    (``Fixtures.sampleAbbrev, abbrevPayload),
    (``Fixtures.sampleRichTheorem, thmPayload),
    (``Fixtures.LabeledPoint, ptPayload),
    (``Fixtures.MeasurableTag, clsPayload),
    (``Fixtures.Stage, stageOutside)
  ]
  let pack := @Informal.DeclSnippet.RenderExternalDeclSnippets.ofPayloads
  let .ok single := pack payloads 32 | throwError "could not pack the declaration batch"
  let #[emitted] := single.chunks | throwError "expected one chunk for six declarations"
  let chunk := emitted.chunk
  checkChunkRoundTrip "decl-chunk" chunk
  let sumSingleTokens := payloads.foldl (fun n p => n + p.2.exports.tokens.size) 0
  unless chunk.records.size == payloads.size && chunk.exports.tokens.size < sumSingleTokens do
    throwError "expected one record per declaration and shared tokens"

  -- 9. Duplicate references and input order must not affect chunk boundaries or keys.
  let .ok store := pack payloads 2 | throwError "could not pack bounded chunks"
  let repeated := payloads.reverse ++ Array.replicate 11 (``Fixtures.sampleDef, defPayload)
  let .ok again := pack repeated 2 | throwError "could not pack repeated declarations"
  unless store == again && store.chunks.size == 3 && store.locators.size == payloads.size do
    throwError "expected three identical chunks and six locators"
  for c in store.chunks, i in [:store.chunks.size] do
    checkChunkRoundTrip c.chunkName c.chunk
    let revision := VersoBlueprint.contentRevisionHex c.json
    unless c.chunk.records.size == 2 && c.revision == revision &&
        c.chunkName == VersoBlueprint.declSnippetStore.chunkName i revision do
      throwError "invalid declaration batch or filename {c.chunkName}"
  let .ok singles := pack payloads 0 | throwError "could not pack with minimum capacity"
  unless singles.chunks.size == payloads.size do
    throwError "a zero limit must still make progress, one declaration per chunk"
  checkTraversalRoundTrip store

  -- 10. Negative validation contracts (out-of-bounds root index, cyclic code table, mismatched chunk key)
  if (validateManualPayload { defPayload with snippet := { defSnip with signatureWide := 999999 } }).isOk then
    throwError "expected validateManualPayload to reject out-of-bounds signatureWide"
  let cyclicExports : DenseSubVersoExport := { code := #[.seq #[0]] }
  if (validateManualPayload { exports := cyclicExports, snippet := { defSnip with signatureWide := 0 } }).isOk then
    throwError "expected validateManualPayload to reject cyclic DenseSubVersoExport"
  if (validateManualChunk { chunk with records := #[("wrong.key", defSnip)] }).isOk then
    throwError "expected validateManualChunk to reject mismatched record key"

  if (pack #[(``Fixtures.sampleDef, thmPayload)] 2).isOk then
    throwError "the store accepted a payload for the wrong declaration"

  -- 11. `ExternalDeclSnippetState` deduplicates matching modules and detects conflicts
  let state0 : Informal.ExternalDeclSnippetState := {}
  let state1 := state0.insert { decl := ``Fixtures.sampleDef, moduleName := `ModA, payload := defPayload }
  let state2 := state1.insert { decl := ``Fixtures.sampleDef, moduleName := `ModB, payload := defPayload }
  let state3 := state2.insert { decl := ``Fixtures.sampleDef, moduleName := `ModC, payload := defPayload }
  unless (state3.groups.getD ``Fixtures.sampleDef #[]).size == 1 do
    throwError "matching payloads across modules should collapse into one bucket"
  let mutatedPayload : ManualDeclPayload := { defPayload with snippet := { defSnip with bodyHidden := !defSnip.bodyHidden } }
  let conflicted := state2.insert { decl := ``Fixtures.sampleDef, moduleName := `ModZ, payload := mutatedPayload }
  unless (conflicted.groups.getD ``Fixtures.sampleDef #[]).size == 2 do
    throwError "conflicting payloads across modules should create a second bucket"

  -- 12. Undocumented structures (with parents/fields), classes, and inductives emit
  -- neither `Core.State.messages` warnings nor `verso.docstring.missing` code-quality
  -- entries, while preserving prior messages and prior lint entries and intact sections.
  let savedMessages ← Core.getMessageLog
  try
    withoutModifyingEnv do
      logWarning m!"sentinel prior warning"
      Lean.Linter.logCodeQualityEntry {
        name := "test.declSnippet.sentinel"
        source := .module (← getEnv).mainModule
        value := .dict {("sentinel", 1)}
      }
      let messagesBefore ← (← Core.getMessageLog).toList.mapM fun m => do
        pure (m.severity, ← m.toString)
      let lintBefore :=
        (Lean.Linter.codeQualityLogExt.getState (← getEnv)).map (toJson ·.entry |>.compress)

      let (_, undocParentSnip) ← captureOne ``Fixtures.UndocumentedParent
      let (_, undocChildSnip) ← captureOne ``Fixtures.UndocumentedChild
      let (_, undocClassSnip) ← captureOne ``Fixtures.UndocumentedClass
      let (_, undocChoiceSnip) ← captureOne ``Fixtures.UndocumentedChoice

      let messagesAfter ← (← Core.getMessageLog).toList.mapM fun m => do
        pure (m.severity, ← m.toString)
      let lintAfter :=
        (Lean.Linter.codeQualityLogExt.getState (← getEnv)).map (toJson ·.entry |>.compress)
      unless messagesAfter == messagesBefore do
        throwError "undocumented snippet capture altered Core message log: before={repr messagesBefore}, after={repr messagesAfter}"
      unless lintAfter == lintBefore do
        throwError "undocumented snippet capture altered codeQualityLogExt: before={repr lintBefore}, after={repr lintAfter}"

      unless undocParentSnip.declKind == .«structure» &&
          undocParentSnip.sections.any (fun s => s.kind == .fields && s.members.any (·.name.endsWith ".baseVal")) do
        throwError "UndocumentedParent missing expected field section"
      unless undocChildSnip.declKind == .«structure» &&
          undocChildSnip.sections.any (fun s => s.kind == .parents && !s.parents.isEmpty) do
        throwError "UndocumentedChild missing expected parents section"
      let some undocFields := undocChildSnip.sections.find? (·.kind == .fields)
        | throwError "UndocumentedChild missing fields section"
      unless undocFields.members.any (fun m => m.name.endsWith ".baseVal" && !m.inheritedFrom.isEmpty && m.docstring?.isNone) &&
          undocFields.members.any (fun m => m.name.endsWith ".extraVal" && m.docstring?.isNone) do
        throwError "UndocumentedChild missing expected inherited/direct undocumented fields"
      unless undocClassSnip.declKind == .«class» &&
          undocClassSnip.sections.any (fun s => s.kind == .methods && s.members.any (fun m => m.name.endsWith ".measure" && m.docstring?.isNone)) do
        throwError "UndocumentedClass missing expected methods section"
      let some undocCtors := undocChoiceSnip.sections.find? (·.kind == .constructors)
        | throwError "UndocumentedChoice missing constructors section"
      unless undocCtors.members.any (fun m => m.name.endsWith ".left" && m.docstring?.isNone) &&
          undocCtors.members.any (fun m => m.name.endsWith ".right" && m.docstring?.isNone) do
        throwError "UndocumentedChoice missing expected undocumented constructors"
  finally
    Core.setMessageLog savedMessages

#eval declSnippetProducerTests

-- Elaborating `@[blueprint]` on undocumented structures and inductives logs no messages
-- and records no `verso.docstring.missing` code-quality entries.
#guard_msgs in
@[blueprint "decl_snippet_undocumented_struct"]
structure UndocumentedAnnotated extends Fixtures.UndocumentedParent where
  tag : Nat

#guard_msgs in
@[blueprint "decl_snippet_undocumented_inductive"]
inductive UndocumentedAnnotatedChoice where
  | first (n : Nat)
  | second

#eval show MetaM Unit from do
  let missing := (Lean.Linter.codeQualityLogExt.getState (← getEnv)).filter fun e =>
    e.entry.name == "verso.docstring.missing"
  unless missing.isEmpty do
    throwError "unexpected verso.docstring.missing code-quality entries: {missing.map (toJson ·.entry |>.compress)}"

-- Optional fields in persisted popup rows use the same tagged objects as VIR.
#eval show IO Unit from do
  let row := toJson (.renderError "Broken" "unavailable" none : DeclPopupItem)
  let .ok fields := row.getObjVal? "fields" | throw <| IO.userError "missing renderError fields"
  for invalid in #[
      Json.null,
      Json.mkObj [("kind", .str "unknown")],
      Json.mkObj [("kind", .str "none"), ("value", .str "unexpected")],
      Json.mkObj [("kind", .str "some")],
      Json.mkObj [("kind", .str "some"), ("value", .str "#source"), ("extra", .null)]] do
    let bad := row.setObjVal! "fields" (fields.setObjVal! "sourceHref" invalid)
    if (fromJson? (α := DeclPopupItem) bad).isOk then
      throw <| IO.userError s!"accepted invalid sourceHref option {invalid.compress}"

-- A canonical payload can coexist with a missing or failed occurrence.
#eval show IO Unit from do
  let decl : Informal.Data.ExternalRef := {
    written := `Alias, binding? := some { canonical := `Module.example, sourceHref? := some "#source" } }
  let lookup := fun (name : Name) => if name == decl.requestName then some "record" else none
  let resolve := Informal.ExternalCode.resolveDeclRow lookup
  let .snippet "record" (some _) _ := resolve decl
    | throw <| IO.userError "expected a canonical snippet and an occurrence badge"
  unless resolve { decl with binding? := none } == .missing "Alias" do
    throw <| IO.userError "missing reference should retain the written name"
  let err := Informal.ExternalDeclRenderError.exception decl.requestName "failed"
  unless resolve (decl.mapBinding fun b => { b with renderError? := some err }) == .renderError "Alias" err.message decl.sourceHref? do
    throw <| IO.userError "an explicit render error must take precedence over a captured payload"
  let unavailable := Informal.ExternalDeclRenderError.moduleUnavailable decl.requestName
  unless Informal.ExternalCode.resolveDeclRow (fun _ => none : Name → Option String) decl ==
      .renderError "Alias" unavailable.message decl.sourceHref? do
    throw <| IO.userError "absent payload should produce a diagnostic row"


-- 13. End-to-end `registerExternalRef` → `RenderModel` → `PreviewManifest` chunk emission
tex_prelude "\\newcommand{\\DeclSnipMacro}{\\mathbb{N}}"

open Informal in
set_option doc.verso true in
/-- See {bpref "decl_snippet_manifest_thm"}[the statement]. -/
@[blueprint "decl_snippet_manifest_thm"]
theorem declSnippetManifestThm : Fixtures.sampleDef = 0 := rfl

section ManifestDoc
open Informal

#docs (Verso.Genre.Manual) declSnippetManifestDoc "Declaration snippet manifest test" :=
:::::::

:::theorem "decl_snippet_manifest_thm"
Uses $\DeclSnipMacro$.
:::

:::lemma_ "decl_snippet_repeat"
A second statement.
:::
:::proof "decl_snippet_repeat" (lean := "declSnippetManifestThm, Nat.add_comm")
Reuse the linked declaration and a proof-only helper.
:::

:::::::

end ManifestDoc

#eval Verso.VersoBlueprintTests.Blueprint.Support.withCapturedModel fun declSnippetManifestModel => do
  let impls := declSnippetManifestModel.withExtensions extension_impls%
  let (_, state) ← Informal.traverseManualBlocks declSnippetManifestDoc.toPart.content impls
    (fun msg => throw <| IO.userError msg)
  let files ← Informal.PreviewManifest.buildPreviewDataFiles none impls
    (fun msg => throw <| IO.userError msg)
    (Informal.PreviewManifest.PreparedPreviewState.prepare state)
  unless (files.manifest.texPrelude.splitOn "\\DeclSnipMacro").length > 1 do
    throw <| IO.userError s!"expected manifest.texPrelude to contain \\DeclSnipMacro, got: {files.manifest.texPrelude}"
  let expectedDecl := (``declSnippetManifestThm).toString
  let declEntries := files.manifest.previews.filter (·.targetKind == .leanDecl)
  let some declEntry := declEntries.find? (·.label == ``declSnippetManifestThm)
    | throw <| IO.userError s!"missing .leanDecl manifest entry for {expectedDecl}"
  unless declEntries.all (·.declPopupItems.size == 1) do
    throw <| IO.userError "expected one popup row per external declaration entry"
  let #[.snippet loc _ _] := declEntry.declPopupItems
    | throw <| IO.userError s!"expected a snippet row on .leanDecl entry for {expectedDecl}"
  unless loc.recordKey == expectedDecl && loc.chunkName.startsWith "decls-" && loc.chunkName.endsWith ".json" do
    throw <| IO.userError s!"unexpected snippet locator: {repr loc}"
  let blockEntries := files.manifest.previews.filter (·.targetKind == .block)
  unless !blockEntries.isEmpty && blockEntries.all (fun e => e.codeOnlyPreview || e.declPopupItems.isEmpty) do
    throw <| IO.userError "expected ordinary prose entries to have no declaration rows"
  let some emittedChunk := files.declSnippetChunks.find? (·.chunkName == loc.chunkName)
    | throw <| IO.userError s!"missing emitted chunk {loc.chunkName} in files.declSnippetChunks"
  let some capture := Informal.TraversalIndex.ExternalDeclSnippets.lookupLocator? state ``declSnippetManifestThm
    | throw <| IO.userError "missing traversal locator"
  unless capture.revision != loc.revision && capture.recordKey == loc.recordKey do
    throw <| IO.userError "resolving a docstring link should re-key its chunk, preserving record identity"
  unless emittedChunk.revision == loc.revision &&
      VersoBlueprint.contentRevisionHex emittedChunk.json == loc.revision do
    throw <| IO.userError "emitted chunk revision mismatch"
  unless (Json.parse emittedChunk.json).isOk && (emittedChunk.json.splitOn expectedDecl).length > 1 do
    throw <| IO.userError s!"emitted chunk JSON missing {expectedDecl}"
  let snippets := (← Informal.Graft.RenderContext.ofFiles files).snippets
  let some (exports, linked) := snippets.snippet? declEntry.label
    | throw <| IO.userError "Native lookup lost the re-keyed declaration"
  let label := Name.mkSimple "decl_snippet_manifest_thm"
  let key := Informal.PreviewCache.statementKey label
  let .ok { href := some href, .. } := Informal.RenderingResolution.reference state label
    | throw <| IO.userError "Missing fixture destination"
  let html := Informal.DeclSnippet.renderDeclSnippetSelfContained exports linked
  let #[trigger] := collectHtmlElements (·.contains ("data-bp-preview-key", key)) html
    | throw <| IO.userError "Expected one preview of the declaration statement"
  let #[.element "a" attrs text] := collectHtmlElements (·.contains ("href", href)) trigger
    | throw <| IO.userError "The statement preview must wrap its own link"
  unless text.render == "the statement" do
    throw <| IO.userError "Native replay lost the authored text or destination"
  unless attrs.any (·.1 == "data-bp-site-fragment") == href.startsWith "#" do
    throw <| IO.userError "Incorrect site ownership of a fragment"
  -- The occurrence supplies a different source link, but both rows must
  -- follow the declaration into its final chunk after reference selection.
  let .ok node := Informal.TraversalIndex.Nodes.required state label
    | throw <| IO.userError "Missing fixture node"
  let #[decl] := node.externalRefs | throw <| IO.userError "Expected one declaration"
  let changed ← exportExternalStatement impls state node (decl.mapBinding fun b => { b with sourceHref? := some "#occurrence" })
  let some entry := changed.manifest.findEntry? key | throw <| IO.userError "Missing code-only statement"
  let some #[(panelKey, .snippet actual ..)] := entry.panelOverrides?
    | throw <| IO.userError "Missing occurrence override"
  let some panel := changed.manifest.findEntry? panelKey | throw <| IO.userError "Missing canonical panel"
  let #[.snippet expected ..] := panel.declPopupItems | throw <| IO.userError "Missing canonical locator"
  unless actual == expected && actual.revision != capture.revision && actual.recordKey == capture.recordKey do
    throw <| IO.userError "The override did not follow the canonical declaration into its final chunk"
  let context ← Informal.Graft.RenderContext.ofFiles changed
  let .ok #[(_, body)] ← context.codeHtmlEntries entry | throw <| IO.userError "No native code panel"
  unless hasSubstr body trigger.render && hasSubstr body "#occurrence" do
    throw <| IO.userError "Native code panel lost the docstring reference or occurrence source"
  -- Reuse the same captured reference in a field. Its owner must not change
  -- link selection. Replaying the capture outside this site keeps only the text.
  let some (_, raw) := Informal.TraversalIndex.ExternalDeclSnippets.lookupSnippet? state declEntry.label
    | throw <| IO.userError "Missing the original declaration capture"
  let field := { raw with docstring? := none, sections := #[{
    kind := .fields, label := "Fields", members := #[{
      owner := raw.decl, name := "field", signature := raw.signatureWide, docstring? := raw.docstring? }] }] }
  let index := Informal.PreviewManifest.PreviewArtifactIndex.ofFiles files
  let resolved := Informal.PreviewBody.resolveDocstrings state index.isDefaultKey field
  unless resolved.sections[0]!.members[0]!.docstring? == linked.docstring? && linked.docstring? != raw.docstring? do
    throw <| IO.userError "Field references should resolve exactly as declaration references"
  let absent := Informal.PreviewBody.resolveDocstrings (Verso.Genre.Manual.TraverseState.initialize {}) (fun _ => false) field
  let docs := absent.sections[0]!.members[0]!.docstring?
  unless docs != raw.docstring? do
    throw <| IO.userError "A missing site target should remove the unresolved reference"
  for unlinked in [raw.docstring?, docs] do
    let html := (Informal.DeclSnippet.renderDocstringBlocksHtml unlinked).render
    unless hasSubstr html "the statement" && !hasSubstr html "<a " && !hasSubstr html "data-bp-preview-key" do
      throw <| IO.userError "Outside the selected site the reference should remain plain text"
  -- A traversal lookup can return a chunk whose embedded name differs from its key.
  let misnamed := { snippets with chunk? := fun _ => some { emittedChunk with chunkName := "other" } }
  unless (misnamed.resolve? loc).isNone &&
      (snippets.resolve? { loc with revision := "stale" }).isNone &&
      (snippets.resolve? { loc with recordKey := "absent" }).isNone do
    throw <| IO.userError "Native lookup must select the emitted chunk, revision and record"
  -- Verify `files.declSnippetChunks` only contains chunks referenced by manifest entries
  let referencedNames := files.manifest.previews.flatMap fun entry =>
    entry.declPopupItems.filterMap fun
      | .snippet locator .. => some locator.chunkName
      | _ => none
  unless referencedNames.all (fun name => files.declSnippetChunks.any (·.chunkName == name)) do
    throw <| IO.userError "a popup row refers to a missing snippet chunk"
  unless files.declSnippetChunks.all (fun c => referencedNames.contains c.chunkName) do
    throw <| IO.userError "unreferenced snippet chunk was emitted"


-- A page and its post-render steps must agree on every displayed declaration.
-- Split the two captures so only the one containing a site reference changes.
open Informal.TraversalIndex.ExternalDeclSnippets
open Verso.VersoBlueprintTests.Blueprint.Support (withCapturedModel countSubstr)
#eval withCapturedModel fun model => IO.FS.withTempDir fun root => do
  let linked := ``declSnippetManifestThm
  let expected := #[(linked, 2), (``Nat.add_comm, 1)]
  let captured := model.externalDeclSnippets
  let lookup := Informal.DeclSnippet.Lookup.ofChunks (Std.HashMap.ofArray captured.locators).get? captured.chunks
  let payloads ← expected.mapM fun (name, _) => do
    let some (exports, snippet) := lookup.snippet? name
      | throw <| IO.userError s!"Missing capture for {name}"
    return (name, ({ exports, snippet } : ManualDeclPayload))
  let store ← IO.ofExcept <| Informal.DeclSnippet.RenderExternalDeclSnippets.ofPayloads payloads 1
  let checked ← IO.mkRef false
  let step : Informal.PreviewManifest.BlueprintExtraStep := fun prepared => do
    let some files := prepared.previewFiles? | throw <| IO.userError "Missing site files"
    let graft := (← Informal.Graft.RenderContext.ofFiles files).snippets
    let html ← IO.FS.readFile (prepared.config.destination / "html-single" / "index.html")
    for (name, occurrences) in expected do
      unless countSubstr html s!"data-decl=\"{name}\"" == occurrences do
        throw <| IO.userError s!"Expected {occurrences} rendered occurrences of {name}"
      let some original := List.lookup name store.locators.toList
        | throw <| IO.userError s!"Missing input locator for {name}"
      let some finalLoc := graft.locator? name
        | throw <| IO.userError s!"Missing published locator for {name}"
      unless (original.revision != finalLoc.revision) == (name == linked) do
        throw <| IO.userError s!"Unexpected revision for {name}"
      unless hasSnippet prepared.state name && lookupLocator? prepared.state name == some finalLoc do
        throw <| IO.userError s!"Post-render lookup disagrees with the published locator for {name}"
      let some pageSnippet := lookupSnippet? prepared.state name
        | throw <| IO.userError s!"Missing post-render snippet for {name}"
      unless graft.snippet? name == some pageSnippet do
        throw <| IO.userError s!"Page and graft snippets differ for {name}"
    checked.set true
  let (messages, code) ← IO.FS.withIsolatedStreams <|
    Informal.buildSite (.standalone { model with externalDeclSnippets := store })
      declSnippetManifestDoc.toPart [] (config := {
        features := {}, destination := root / "site", emitHtmlSingle := .immediately, emitHtmlMulti := .no })
      (extraSteps := [step])
  unless code == 0 && (← checked.get) do
    throw <| IO.userError s!"Declaration site check failed: {messages}"

end Verso.VersoBlueprintTests.DeclSnippet
