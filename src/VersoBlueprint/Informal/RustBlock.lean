/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.Environment
import VersoBlueprint.Informal.Block.Assets
import VersoBlueprint.Informal.Block.Common
import VersoBlueprint.Informal.Block.Store
import VersoBlueprint.Informal.Code
import VersoBlueprint.Lib.ExtensionDecode
import VersoBlueprint.Profiling
import VersoBlueprint.Informal.RustPanel
import VersoBlueprint.TeX
import VersoBlueprint.TraversalIndex

open Verso Doc Elab
open Verso.Genre Manual
open Lean Lean.Elab

namespace Informal

def rustBlockAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Block.Assets.codeAssetBundle.withCss [Informal.Rust.css]

block_extension Block.informalRustCode (data : Informal.Rust.InlineCodeData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := Informal.Rust.InlineCodeData) data
        (fun _ => s!"Malformed Rust data: {data}")
      | pure none
    if let some _ := Informal.TraversalIndex.RustInlineCode.object? (← get) cdata.label then
      pure none
    else
      let path ← (·.path) <$> read
      let _ ← Verso.Genre.Manual.externalTag id path s!"--informal-rust-code-{cdata.label}"
      modify fun s => Informal.TraversalIndex.RustInlineCode.saveId s cdata.label id
      modify fun s => Informal.TraversalIndex.RustInlineCode.saveData s cdata.label cdata
      pure none
  toTeX := some <| fun _goI _goB _id data _blocks => do
      let some cdata ← ExtensionDecode.decode? (α := Informal.Rust.InlineCodeData) data
          (fun _ => s!"Malformed Rust code data: {data}")
        | pure .empty
      let title := s!"Rust code for {cdata.label}"
      pure <| Informal.TeX.verbatimBlock title cdata.raw
  extraCss := rustBlockAssetBundle.css
  extraJs := rustBlockAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI _goB id data _blocks => do
      let some cdata ← ExtensionDecode.decode? (α := Informal.Rust.InlineCodeData) data
          (fun _ => s!"Malformed Rust code data: {data}")
        | pure .empty
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s cdata.label with
        | some display => Informal.Rust.codePanelHeader display
        | none => Informal.Rust.fallbackCodePanelHeader
      pure <| Informal.Rust.renderRawCodePanel panelHeader s!"Rust code for {cdata.label}" cdata.raw
        attrs (folded := cdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

private def rustImpl : CodeBlockExpanderOf Informal.CodeConfig
  | cfg, contents => do
    let data : Informal.Rust.InlineCodeData := {
      label := cfg.label
      raw := contents.getVersoCodeBlock
      foldCodeBlock := verso.blueprint.foldCodeBlocks.get (← getOptions)
    }
    let fenceRef ← getRef
    let sourceText := SourceData.originalCodeBlockText? contents
    let project ← liftM <| Environment.sourceProject
    let source ← liftM <| Environment.sourceAt cfg.label project (some `implementation) (some `rust) `rust
      (.text contents.getVersoCodeBlock sourceText) fenceRef
    let some _ ← Environment.contribute cfg.label { introduces := true, sources := #[source] }
      | ``(Block.concat #[])
    ``(Block.other (Block.informalRustCode $(quote data)) #[])

@[code_block]
def rust : CodeBlockExpanderOf Informal.CodeConfig
  | cfg, contents => do
    Profile.withDocElab "code_block" "rust" <| rustImpl cfg contents

end Informal
