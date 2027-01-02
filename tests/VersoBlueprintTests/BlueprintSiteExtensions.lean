/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Site

/-!
Real Lean `extension_impls%` identity guard for `VersoBlueprint.Site`.
Intentionally imports ONLY `VersoBlueprint.Site` (no `Slides` or test modules)
and verifies that `extension_impls%` registers the exact expected set of
Blueprint Manual block and inline extension descriptors.
-/

open Lean
open Verso.Genre.Manual

namespace Verso.VersoBlueprintTests.BlueprintSiteExtensions

private def siteImpls : ExtensionImpls := extension_impls%

private def isBlueprintExtensionName (n : Name) : Bool :=
  match n.getRoot with
  | `Informal | `VersoBlueprint => true
  | _ => false

private def sortedNames (names : Array Name) : Array Name :=
  names.qsort (fun a b => a.toString < b.toString)

private def registeredBlueprintKeys (m : Lean.NameMap Dynamic) : Array Name :=
  let keys := m.foldl (init := #[]) fun acc k _ =>
    if isBlueprintExtensionName k then acc.push k else acc
  sortedNames keys

private def expectedBlockExtensions : Array Name := sortedNames #[
  `Informal.Block.externalMarkup,
  `Informal.Block.groupMetadata,
  `Informal.Block.informal,
  `Informal.Block.informalCode,
  `Informal.Block.informalForeignCode,
  `Informal.Block.informalForeignSource,
  `Informal.Block.informalForeignSourceExcerpt,
  `Informal.Commands.Block.bibliography,
  `Informal.Commands.Block.graph,
  `Informal.Commands.Block.summary,
  `Informal.Graft.Block.blueprintGraftNode,
  `Informal.Source.Block.sourceDocument
]

private def expectedInlineExtensions : Array Name := sortedNames #[
  `Informal.Cite.Inline.bpCite,
  `Informal.Docstring.Inline.bpExternalImage,
  `Informal.Inline.informal,
  `Informal.Math.Inline.bpMath
]

#eval show IO Unit from do
  let actualBlocks := registeredBlueprintKeys siteImpls.blockDescrs
  unless actualBlocks == expectedBlockExtensions do
    throw <| IO.userError
      s!"VersoBlueprint.Site block extension_impls% mismatch:\n  expected: {expectedBlockExtensions.toList}\n  actual:   {actualBlocks.toList}"
  let actualInlines := registeredBlueprintKeys siteImpls.inlineDescrs
  unless actualInlines == expectedInlineExtensions do
    throw <| IO.userError
      s!"VersoBlueprint.Site inline extension_impls% mismatch:\n  expected: {expectedInlineExtensions.toList}\n  actual:   {actualInlines.toList}"

end Verso.VersoBlueprintTests.BlueprintSiteExtensions
