/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.DeclSnippet
import VersoBlueprint.DeclSnippet.Render
import VersoBlueprint.Lib.PreviewSource
import VersoBlueprintTests.BlueprintAttribute.DocstringProvider
import VersoBlueprintTests.Blueprint.Support

open Lean Informal
open Verso Verso.Genre.Manual
open Verso.VersoBlueprintTests.Blueprint.Support

namespace Verso.VersoBlueprintTests.BlueprintDocstringReferences

private def manualImpls : ExtensionImpls := extension_impls%

-- These facts are checked after importing the compiled provider, before placement.
/-- info: true -/
#guard_msgs in
#eval show CoreM Bool from do
  let state := Informal.Environment.informalExt.getState (← getEnv)
  let some node := state.inventory.get? (Name.mkSimple "attr.doc.source") | return false
  let some statement := node.ownDocstringStatement? | return false
  let some late := state.inventory.get? (Name.mkSimple "attr.doc.late") | return false
  pure <|
    statement.ownDocstring.isSome && (node.proseView `blueprintFixtures `verso `proof).isNone &&
    node.usesOn `statement == #[
      { label := Name.mkSimple "attr.doc.target", intent := .technical },
      { label := Name.mkSimple "attr.doc.automatic", origin := .automatic, intent := .auxiliary }
    ] &&
      node.usesOn `proof == #[{ label := Name.mkSimple "attr.doc.proof" }] &&
    (late.proseView `blueprintFixtures `verso `statement).isNone &&
    (late.usesOn `statement).map (·.label) == #[Name.mkSimple "attr.doc.target"] &&
    (state.nodeRegistrations.getD (Name.mkSimple "attr.doc.source") {}).localRegistrations.isEmpty && state.activeDirective.isNone

-- Ambiguous prose must suppress even a resolvable own docstring. Keep the
-- conflicting editions local to this query so the imported fixture stays valid.
#eval show CoreM Unit from do
  let label := Name.mkSimple "attr.doc.source"
  let env ← getEnv
  let some node := (Informal.Environment.informalExt.getState env).inventory.get? label
    | throwError "Missing the attributed declaration"
  let some own := node.ownDocstringStatement? | throwError "Missing direct docstring"
  let select := fun env => PreviewSource.environmentSelection? env label (some .statement)
  unless (select env).any (·.unverifiedDocstring) do
    throwError "Expected the original direct docstring"
  let edition (origin : Name) : SourceData.SourceSelection := {
    own with
    destination := ⟨⟨label, origin, `verso⟩, some `statement⟩
    payload := .prose { blocks := #[.para #[.text "An authored edition"]] } }
  let ambiguous := { node with sources := node.sources ++ #[edition `first, edition `second] }
  let env := Informal.Environment.informalExt.modifyState env fun state =>
    { state with inventory := state.inventory.insert label ambiguous }
  unless (select env).isNone do
    throwError "Ambiguous prose unexpectedly fell back to the declaration docstring"

#docs (Genre.Manual) includedDoc "Docstring references" :=
:::::::
{includeBlueprintModule VersoBlueprintTests.BlueprintAttribute.DocstringProvider}
:::::::

#docs (Genre.Manual) placedDoc "Individual docstring placement" :=
:::::::
{blueprint_node "attr.doc.target"}

{blueprint_node "attr.doc.source"}

{blueprint_node "attr.doc.link"}

{blueprint_node "attr.doc.automatic"}

{blueprint_node "attr.doc.excluded"}

{blueprint_node "attr.doc.proof"}
:::::::

-- Both placement surfaces resolve forward references through ordinary traversal.
/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  for doc in #[includedDoc, placedDoc] do
    let (html, state) ← renderManualDocHtmlStringAndState manualImpls doc (model := model)
    let some source := Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.doc.source")
      | return false
    let some target := Informal.TraversalIndex.Nodes.renderedData? state (Name.mkSimple "attr.doc.target")
      | return false
    let some href := Informal.TraversalIndex.Nodes.href? state (Name.mkSimple "attr.doc.target")
      | return false
    unless source.statementUses.map (·.label) ==
        #[Name.mkSimple "attr.doc.target", Name.mkSimple "attr.doc.automatic"] &&
        source.proofUses.map (·.label) == #[Name.mkSimple "attr.doc.proof"] &&
        hasSubstr html s!"href=\"{href}\"" &&
        hasSubstr html s!"{target.displayTitle state}</a>" &&
        hasSubstr html "<strong>the comparison</strong>" &&
        hasSubstr html "bp_math inline" &&
        !hasSubstr html "[??]" do
      return false
  return true

-- Editor Markdown and declaration panels retain readable fallback text, including
-- empty references, without requiring a Blueprint site or creating graph edges.
/-- info: true -/
#guard_msgs in
#eval show MetaM Bool from do
  let decl := ``BlueprintAttribute.DocstringProvider.source
  let some (.inr doc) ← findInternalDocString? (← getEnv) decl | return false
  let some markdown ← findSimpleDocString? (← getEnv) decl | return false
  let html := Informal.DeclSnippet.renderDocstringBlocksHtml
    (some (Informal.Docstring.manualBlocks (.inr doc))) |>.render
  pure <| hasSubstr markdown "attr.doc.target" && hasSubstr markdown "the comparison" &&
    hasSubstr html "<code>attr.doc.target</code>" &&
    hasSubstr html "<strong>the comparison</strong>" && hasSubstr html "bp_math inline"

-- Generated preview data must retain the edges and rendered reference bodies,
-- so downstream manifest consumers see the same semantics as the Manual page.
/-- info: true -/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM Bool from do
  let model ← Informal.captureRenderModel none
  let files ← buildManualPreviewDataFiles manualImpls includedDoc (model := model)
  let key := Informal.PreviewCache.statementKey (Name.mkSimple "attr.doc.source")
  let some entry := files.manifest.previews.find? (·.key == key) | return false
  let some html := (← previewBodyHtml? files key) | return false
  pure <| entry.statementUses == #[
      { label := Name.mkSimple "attr.doc.target", intent := .technical },
      { label := Name.mkSimple "attr.doc.automatic", origin := .automatic, intent := .auxiliary }
    ] && entry.proofUses == #[{ label := Name.mkSimple "attr.doc.proof" }] &&
    hasSubstr html "<strong>the comparison</strong>" &&
    hasSubstr html "data-bp-preview-key="

/--
error: uses reference to bad has invalid '(intent := "mistyped")'; expected one of "regular", "auxiliary", "technical"
-/
#guard_msgs in
set_option doc.verso true in
/-- {uses "bad" (intent := "mistyped")}[] -/
def invalidDocstringIntent : Nat := 0

-- Recovery keeps readable docstring content, but neither the reconstructed
-- payload nor a later attribute may acquire a dependency from invalid metadata.
attribute [blueprint "attr.doc.invalid.recovered"] invalidDocstringIntent

/-- info: true -/
#guard_msgs in
#eval show MetaM Bool from do
  let some (.inr doc) ← findInternalDocString? (← getEnv) ``invalidDocstringIntent
    | return false
  let dependencies := Informal.Docstring.directUses (.inr doc)
  let some node ← Informal.Environment.getNodeInventory? (Name.mkSimple "attr.doc.invalid.recovered")
    | return false
  pure <| dependencies.isEmpty &&
    (node.usesOn `statement).isEmpty &&
    hasSubstr (Informal.DeclSnippet.renderDocstringBlocksHtml
      (some (Informal.Docstring.manualBlocks (.inr doc)))).render "bad"

/-- error: Unexpected named argument `intent` -/
#guard_msgs in
set_option doc.verso true in
/-- {bpref "attr.doc.target" (intent := "technical")}[] -/
def rejectedLinkMetadata : Nat := 0

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let some _ ← findInternalDocString? (← getEnv) ``BlueprintAttribute.DocstringProvider.inherited
    | throwError "Expected Lean to resolve the inherited documentation"
  let some inherited ← Informal.Environment.getNodeInventory? (Name.mkSimple "attr.doc.inherited")
    | throwError "Inherited documentation prevented native registration"
  unless (inherited.defaultProseView `statement).isNone && inherited.uses.isEmpty &&
      (inherited.nativeRefsOn `statement).size == 1 do
    throwError "The attribute must not claim inherited prose or its dependencies"
  let some fallback ← Informal.Environment.getNodeInventory? (Name.mkSimple "attr.doc.markdownFallback")
    | throwError "Unsupported Markdown prevented native registration"
  let some source := fallback.ownDocstringStatement? | throwError "Missing Markdown fallback reference"
  let .ok snapshot ← Informal.Realizations.Assessment.run | throwError "Capture failed"
  let some body := snapshot.verifiedDocstringBlocks? source.selectedDocumentKey
    | throwError "Missing prepared Markdown fallback"
  let #[.para before, .para #[.text separator], .para after] := body.blocks
    | throwError "Expected each Markdown block to be retained"
  unless separator == "---" && (toJson before).compress.contains "Before the Markdown separator." &&
      (toJson after).compress.contains "After the Markdown separator." &&
      (fallback.nativeRefsOn `statement).size == 1 do
    throwError "The Markdown fallback lost comment text or native attachment"

#docs (Genre.Manual) adoptedDoc "Adopted statement dependencies" :=
:::::::
:::definition "attr.doc.inherited"
A statement authored for the declaration with inherited documentation.
:::

:::definition "attr.doc.adopted" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged")
:::
:::::::

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let inherited := Name.mkSimple "attr.doc.inherited"
  let some inheritedNode ← Informal.Environment.getNodeInventory? inherited
    | throwError "Missing explicit statement for inherited-doc declaration"
  unless inheritedNode.hasStatementBody && inheritedNode.uses.isEmpty do
    throwError "The inherited documentation interfered with an explicit replacement statement"
  let adopted := Name.mkSimple "attr.doc.adopted"
  let target := Name.mkSimple "attr.doc.target"
  let expected : Informal.Data.UseRef := { label := target, intent := .technical }
  let some adoptedNode ← Informal.Environment.getNodeInventory? adopted
    | throwError "Missing adopted docstring node"
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | throwError "Could not capture the adopted docstring and its dependencies"
  let #[use] := snapshot.uses.filter (·.source == adopted)
    | throwError "Expected one dependency from the adopted docstring"
  let graph := (Informal.Graph.buildModel snapshot #[adopted]).finish "adopted-docstring" {}
  unless !(adoptedNode.uses.any (·.reference.label == target)) &&
      adoptedNode.usesOn `statement == #[expected] && use.axis == `statement &&
      use.reference == expected && use.use.source == (adoptedNode.adoptedStatement?.bind
        SourceData.SourceSelection.roleKey?).getD default &&
      graph.edges.any (fun edge => edge.source == target && edge.target == adopted &&
        edge.axes == #[Informal.Graph.EdgeAxis.statement]) &&
      !(graph.nodes.any (·.label == Name.mkSimple "attr.doc.link")) do
    throwError "The adopted Verso uses must reach capture and the graph, with its intent and axis"

section DocstringDrift

set_option doc.verso true
-- Read the post-declaration metadata from the synchronous environment.
set_option Elab.async false

-- Add replacement text with add_decl_doc. Lean rejects a second docstring on
-- the same declaration, so overwrite the registered declaration's Verso
-- metadata explicitly to model a post-attribute update.
/-- Old drift marker {uses "attr.doc.target"}[]. -/
@[blueprint "attr.doc.drift"]
theorem driftedDocstring : True := trivial

theorem replacementDocstring : True := trivial

/-- New drift marker {uses "attr.doc.automatic"}[]. -/
add_decl_doc replacementDocstring

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let label := Name.mkSimple "attr.doc.drift"
  let target := Name.mkSimple "attr.doc.target"
  let env ← getEnv
  let .ok (.inr replacement) := Informal.Docstring.directCompiled env ``replacementDocstring
    | throwError "Missing the compiled add_decl_doc replacement"
  try
    modifyEnv fun env =>
      Lean.versoDocStringExt.insert env ``driftedDocstring replacement (allowOverwrite := true)
    let .ok snapshot ← Informal.Realizations.Assessment.run | throwError "Capture failed after docstring replacement"
    let some node ← Informal.Environment.getNodeInventory? label | throwError "Missing drifted registration"
    let some selection := node.ownDocstringStatement? | throwError "Missing registered docstring reference"
    let key := selection.selectedDocumentKey
    unless (snapshot.verifiedDocstringBlocks? key).isNone &&
        snapshot.registry.documents.any (fun doc => doc.key == key && doc.text.isEmpty) &&
        (snapshot.uses.filter (·.source == label)).map (·.reference.label) == #[target] &&
        snapshot.sourceDiagnostics.nodes.any (fun (owner, issue) =>
          owner == label && issue.code == Informal.Realizations.DiagnosticCode.docstringUsesChanged) do
      throwError "Capture did not reject the drifted docstring while retaining the registered dependencies"
    let fallbackSelection? := Informal.PreviewSource.environmentSelection? (← getEnv) label
    let fallbackModel ← unassessedRenderModel
    let html := (← renderManualSelectionHtml manualImpls fallbackSelection? fallbackModel).render
    unless hasSubstr html "New drift marker" &&
        fallbackSelection?.any (·.unverifiedDocstring) do
      throwError "Failed-capture preview selection did not mark the updated own docstring as unverified"
  finally
    setEnv env

end DocstringDrift

section AmbiguousDocstring

set_option doc.verso true
set_option Elab.async false

/-- Compiled Verso documentation. -/
theorem ambiguousAttributeDocstring : True := trivial

run_cmd Lean.addDocStringCore ``ambiguousAttributeDocstring "Competing Markdown documentation."

attribute [blueprint "attr.doc.ambiguous"] ambiguousAttributeDocstring

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let label := Name.mkSimple "attr.doc.ambiguous"
  let some node ← Informal.Environment.getNodeInventory? label | throwError "Missing ambiguous registration"
  let some selection := node.ownDocstringStatement? | throwError "The attribute discarded its ambiguous docstring"
  let .ok snapshot ← Informal.Realizations.Assessment.run | throwError "Capture rejected the ambiguous registration"
  unless selection.format == `versodocstring && selection.ownDocstring.any (·.directUses.isEmpty) &&
      (snapshot.verifiedDocstringBlocks? selection.selectedDocumentKey).isNone &&
      snapshot.sourceDiagnostics.nodes.any (fun (owner, issue) =>
        owner == label && issue.code == Informal.Realizations.DiagnosticCode.ambiguousDocstring) do
    throwError "Capture must diagnose ambiguous attribute docstrings without verifying them for display"

end AmbiguousDocstring


#docs (Genre.Manual) sharedCompiledDocstring "An attributed docstring adopted under another label" :=
:::::::
:::definition "attr.doc.sharedAdoption" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.markdownFallback") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.markdownFallback")
:::
:::::::

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let ownLabel := Name.mkSimple "attr.doc.markdownFallback"
  let adoptedLabel := Name.mkSimple "attr.doc.sharedAdoption"
  let decl := ``BlueprintAttribute.DocstringProvider.markdownFallback
  let state := Informal.Environment.informalExt.getState (← getEnv)
  let raw := Informal.Realizations.Capture.Raw.ofState state
  let plan := Informal.Realizations.Capture.plan { raw with
    nodes := raw.nodes.filter (fun (label, _) => label == ownLabel || label == adoptedLabel)
    authored := #[] }
  let traceStart := (← getTraceState).traces.size
  let .ok observed ← withOptions (·.setBool `trace.blueprint.capture.docstring true)
      (Informal.Realizations.Capture.observe plan)
    | throwError "Could not observe the shared declaration"
  let traceEnd := (← getTraceState).traces.toArray
  let messages ← (traceEnd.extract traceStart traceEnd.size).mapM fun entry => entry.msg.toString
  let conversions := messages.filter (hasSubstr · "Compiled docstring for ")
  let answers := observed.documented.filter (·.request.name == decl)
  let #[first, second] := answers | throwError "Expected two requests for the same docstring"
  unless answers.all (·.result.isOk) &&
      answers.any (·.request.package?.isNone) && answers.any (·.request.package?.isSome) &&
      first.request.context == second.request.context &&
      conversions.size == 1 && conversions.any (hasSubstr · decl.toString) do
    throwError "Expected two independently verified requests and one conversion in the same project"
  let .ok snapshot := Informal.Realizations.Assessment.evaluate plan observed
    | throwError "Could not evaluate the shared docstring observations"
  let store := snapshot.renderDocstringBlocks
  unless snapshot.docstringBlocks.size == 2 && store.bodies.size == 1 &&
      store.selections.size == 2 && store.selections.all (·.2 == 0) do
    throwError "The verified selections did not share one prepared body"
  let model : Informal.RenderModel := { docstringBlocks := store }
  let .ok renderModel := fromJson? (α := Informal.RenderModel) (toJson model)
    | throwError "RenderModel failed JSON round-trip"
  let installed := renderModel.install (TraverseState.initialize {})
  for (key, _) in snapshot.docstringBlocks.toArray do
    let ref := Informal.StatementBlocksRef.docstring (Informal.Realizations.Capture.docstringBlockKey key)
    let blocks := Informal.TraversalIndex.DocstringBlocks.resolve? installed ref
    unless blocks.any (fun prepared => hasSubstr (toJson prepared.blocks).compress "Before the Markdown separator") do
      throwError "A verified selection lost the single stored body during model reconstruction"

#docs (Genre.Manual) authoredOverAdoptedUses "Authored statement overrides adopted uses" :=
:::::::
:::definition "attr.doc.authoredOverride" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (uses := "attr.doc.automatic")
The authored override is the visible statement.
:::
:::::::

#docs (Genre.Manual) splitAuthoredOverAdoptedUses "Split authored statement and adoption" :=
:::::::
:::definition "attr.doc.splitOverride" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged")
:::

:::definition "attr.doc.splitOverride" (uses := "attr.doc.automatic")
The authored override is the visible statement.
:::
:::::::

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let combined := Name.mkSimple "attr.doc.authoredOverride"
  let split := Name.mkSimple "attr.doc.splitOverride"
  let docstringTarget := Name.mkSimple "attr.doc.target"
  let explicitTarget := Name.mkSimple "attr.doc.automatic"
  let .ok snapshot ← Informal.Realizations.Assessment.run | throwError "Capture rejected the authored overrides"
  let expected : Array Informal.Data.UseRef := #[{ label := explicitTarget }]
  for label in #[combined, split] do
    let some node ← Informal.Environment.getNodeInventory? label | throwError "Missing the authored override {label}"
    let some adoption := node.adoptedStatement?.bind (·.adoption) | throwError "Missing the adopted source {label}"
    let uses := snapshot.uses.filter (·.source == label)
    unless node.hasAuthoredStatementBody && node.defaultAdoptedStatement?.isNone &&
        adoption.directUses.any (·.label == docstringTarget) && node.usesOn `statement == expected &&
        (snapshot.defaultVisibleUses label).map (fun use => (use.axis, use.reference)) == #[(`statement, expected[0]!)] &&
        uses.any (fun use => use.reference.label == docstringTarget) do
      throwError "The composed authored statement {label} must keep only the explicit dependency"
    let selection? := Informal.PreviewSource.capturedSelection? (← getEnv) label snapshot
    let model ← Informal.captureRenderModel none
    let html := (← renderManualSelectionHtml manualImpls selection? model).render
    unless hasSubstr html "The authored override is the visible statement." &&
        !hasSubstr html "Untagged documentation" do
      throwError "Preview selection did not choose the authored statement for {label}"

#docs (Genre.Manual) adoptedIntentControls "Adopted dependency intent controls" :=
:::::::
:::definition "attr.doc.agreeingIntent" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (uses := "attr.doc.target") (uses_intent := "technical")
:::

:::definition "attr.doc.shadowedIntent" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (uses := "attr.doc.target") (uses_intent := "regular")
The authored statement supplies its own dependency intent.
:::
:::::::

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let .ok snapshot ← Informal.Realizations.Assessment.run
    | throwError "Capture rejected agreeing or shadowed adopted dependencies"
  let target := Name.mkSimple "attr.doc.target"
  for (labelText, adopted, intent) in
      #[("attr.doc.agreeingIntent", true, Data.UseIntent.technical),
        ("attr.doc.shadowedIntent", false, Data.UseIntent.regular)] do
    let label := Name.mkSimple labelText
    let some node ← Informal.Environment.getNodeInventory? label
      | throwError "Missing the dependency control {label}"
    let expected : Data.UseRef := { label := target, intent }
    let edges := snapshot.defaultVisibleUses label
    unless node.adoptedStatement?.isSome && node.defaultAdoptedStatement?.isSome == adopted &&
        node.usesOn `statement == #[expected] && edges.map (·.reference) == #[expected] do
      throwError "Unexpected selected dependency intent on {label}"

#docs (Genre.Manual) conflictingAdoptedIntent "Conflicting selected dependency intents" :=
:::::::
:::definition "attr.doc.conflictingIntent" (lean := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (leanDocstring := "Verso.VersoBlueprintTests.BlueprintAttribute.DocstringProvider.untagged") (uses := "attr.doc.target") (uses_intent := "regular")
:::
:::::::

open Lean.Elab.Command in
run_cmd liftTermElabM do
  let label := Name.mkSimple "attr.doc.conflictingIntent"
  let target := Name.mkSimple "attr.doc.target"
  let .error issues ← Informal.Realizations.Assessment.run
    | throwError "Capture accepted conflicting equal-authority dependency intents"
  unless issues.any (fun issue =>
      issue.code == Informal.Realizations.DiagnosticCode.conflictingDependencyIntents &&
        issue.subject == label.toString &&
        hasSubstr issue.message s!"conflicting statement dependency intents for '{target}'" &&
        hasSubstr issue.message "existing 'regular', new 'technical'") do
    throwError "Unexpected capture diagnostics for conflicting dependencies: {repr issues}"

end Verso.VersoBlueprintTests.BlueprintDocstringReferences
