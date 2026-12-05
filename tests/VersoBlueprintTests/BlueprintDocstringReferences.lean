/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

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
  let some statement := node.proseView `docstring `statement | return false
  let some proof := node.proseView `verso `proof | return false
  let some late := state.inventory.get? (Name.mkSimple "attr.doc.late") | return false
  pure <|
    statement.hasBody && !proof.hasBody &&
    node.usesOn `statement == #[
      { label := Name.mkSimple "attr.doc.target", intent := .technical },
      { label := Name.mkSimple "attr.doc.automatic", origin := .automatic, intent := .auxiliary }
    ] &&
      node.usesOn `proof == #[{ label := Name.mkSimple "attr.doc.proof" }] &&
    (late.proseView `verso `statement).any (fun body => !body.hasBody) &&
    (late.usesOn `statement).map (·.label) == #[Name.mkSimple "attr.doc.target"] &&
    (state.nodeRegistrations.getD (Name.mkSimple "attr.doc.source") {}).localRegistrations.isEmpty && state.activeDirective.isNone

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
#eval show IO Bool from do
  for doc in #[includedDoc, placedDoc] do
    let (html, state) ← renderManualDocHtmlStringAndState manualImpls doc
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
  let html := Informal.Docstring.versoDocstringToHtml doc |>.render
  pure <| hasSubstr markdown "attr.doc.target" && hasSubstr markdown "the comparison" &&
    hasSubstr html "<code>attr.doc.target</code>" &&
    hasSubstr html "<strong>the comparison</strong>" && hasSubstr html "bp_math inline"

-- Generated preview data must retain the edges and rendered reference bodies,
-- so downstream manifest consumers see the same semantics as the Manual page.
/-- info: true -/
#guard_msgs in
#eval show IO Bool from do
  let files ← buildManualPreviewDataFiles manualImpls includedDoc
  let key := Informal.PreviewCache.statementKey (Name.mkSimple "attr.doc.source")
  let some entry := files.manifest.previews.find? (·.key == key) | return false
  let some html := files.htmlCache.findHtml? key | return false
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
  let (_, dependencies) ← Informal.Docstring.versoDocstringToManualBlocks doc
  let some node ← Informal.Environment.getNodeInventory? (Name.mkSimple "attr.doc.invalid.recovered")
    | return false
  pure <| dependencies.isEmpty &&
    (node.usesOn `statement).isEmpty &&
    hasSubstr (Informal.Docstring.versoDocstringToHtml doc).render "bad"

/-- error: Unexpected named argument `intent` -/
#guard_msgs in
set_option doc.verso true in
/-- {bpref "attr.doc.target" (intent := "technical")}[] -/
def rejectedLinkMetadata : Nat := 0

#eval show CoreM Unit from do
  let some _ ← findInternalDocString? (← getEnv) ``BlueprintAttribute.DocstringProvider.inherited
    | throwError "Expected Lean to resolve the inherited documentation"
  let some inherited ← Informal.Environment.getNodeInventory? (Name.mkSimple "attr.doc.inherited")
    | throwError "Inherited documentation prevented native registration"
  unless (inherited.defaultProseView `statement).isNone && inherited.uses.isEmpty &&
      (inherited.nativeRefsOn `statement).size == 1 do
    throwError "The attribute must not claim inherited prose or its dependencies"
  let some fallback ← Informal.Environment.getNodeInventory? (Name.mkSimple "attr.doc.markdownFallback")
    | throwError "Unsupported Markdown prevented native registration"
  let some body := fallback.proseView `docstring `statement | throwError "Missing Markdown fallback"
  let #[.para #[.text text]] := body.blocks | throwError "Expected a plain-text fallback"
  unless text.contains "Before the Markdown separator.\n\n---\n\nAfter the Markdown separator." &&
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
  let .ok snapshot ← Informal.Realizations.Capture.capture
    | throwError "Could not capture the adopted docstring and its dependencies"
  let #[use] := snapshot.uses.filter (·.source == adopted)
    | throwError "Expected one dependency from the adopted docstring"
  let graph := (Informal.Graph.buildModel snapshot #[adopted]).finish "adopted-docstring" {}
  unless adoptedNode.usesOn `statement == #[expected] && use.role == `statement &&
      use.reference == expected && use.selected.isOk &&
      graph.edges.any (fun edge => edge.source == target && edge.target == adopted &&
        edge.axes == #[Informal.Graph.EdgeAxis.statement]) &&
      !(graph.nodes.any (·.label == Name.mkSimple "attr.doc.link")) do
    throwError "The adopted Verso uses must reach capture and the graph, with its intent and axis"

end Verso.VersoBlueprintTests.BlueprintDocstringReferences
