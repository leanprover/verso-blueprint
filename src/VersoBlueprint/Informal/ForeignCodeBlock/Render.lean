/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.ForeignCode.Render
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block.Common
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.ForeignCodeBlock
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

open Verso.Genre Manual
open Lean

namespace Informal

def foreignCodeAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Block.Assets.codeAssetBundle.withCss [Informal.ForeignCode.css]

@[block_extension Block.informalForeignCode]
public def Block.informalForeignCode.descr : BlockDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
        (fun _ => s!"Malformed foreign code data: {data}")
      | pure none
    if let some _ := Informal.TraversalIndex.ForeignInlineCode.object? (← get)
        cdata.label cdata.origin cdata.language cdata.role then
      pure none
    else
      let path ← (·.path) <$> read
      let _ ← Verso.Genre.Manual.externalTag id path
        s!"--informal-foreign-code-{cdata.label}-{cdata.origin}-{cdata.language}-{cdata.role}"
      modify fun s =>
        let s := Informal.TraversalIndex.ForeignInlineCode.saveId s
          cdata.label cdata.origin cdata.language cdata.role id
        Informal.TraversalIndex.ForeignInlineCode.saveData s
          cdata.label cdata.origin cdata.language cdata.role cdata
      pure none
  toTeX := some <| fun _goI goB _id data blocks => do
      let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
          (fun _ => s!"Malformed foreign code data: {data}")
        | pure .empty
      let title := s!"{cdata.displayLanguage} code for {cdata.label}"
      if blocks.isEmpty then
        pure <| Informal.TeX.verbatimBlock title cdata.raw
      else
        let body ← blocks.mapM goB
        pure <| Informal.TeX.boldHeadingBlocks title body
  extraCss := foreignCodeAssetBundle.css
  extraJs := foreignCodeAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI goB id data blocks => do
      let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
          (fun _ => s!"Malformed foreign code data: {data}")
        | pure .empty
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s cdata.label with
        | some display => Informal.codePanelHeaderFor cdata.displayLanguage display
        | none => Informal.fallbackCodePanelHeaderFor cdata.displayLanguage
      let panelBody ←
        if blocks.isEmpty then
          pure <| Informal.ForeignCode.renderFallbackHtml cdata
        else
          .seq <$> blocks.mapM goB
      pure <| mkCodePanel panelHeader s!"{cdata.displayLanguage} code for {cdata.label}"
        .empty panelBody attrs (folded := cdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

end Informal
