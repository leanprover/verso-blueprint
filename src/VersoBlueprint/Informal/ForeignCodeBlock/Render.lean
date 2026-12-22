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

private def registerForeignPanelTraverse
    (id : Verso.Multi.InternalId) (tagPrefix : String)
    (label origin language role : Name) :
    ReaderT TraverseContext (StateT TraverseState (Verso.BuildLogT IO))
      (Option (Verso.Doc.Block Manual)) := do
  if let some _ := Informal.TraversalIndex.ForeignInlineCode.object? (← get)
      label origin language role then
    pure none
  else
    let path ← (·.path) <$> read
    let _ ← Verso.Genre.Manual.externalTag id path
      s!"{tagPrefix}-{label}-{origin}-{language}-{role}"
    modify fun s =>
      Informal.TraversalIndex.ForeignInlineCode.saveId s
        label origin language role id
    pure none

private def foreignPanelHeader (s : TraverseState) (label : Data.Label)
    (displayLanguage : String) : Informal.CodePanelHeader :=
  match Informal.TraversalIndex.Nodes.display? s label with
  | some display => Informal.codePanelHeaderFor displayLanguage display
  | none => Informal.fallbackCodePanelHeaderFor displayLanguage

@[block_extension Block.informalForeignCode]
public def Block.informalForeignCode.descr : BlockDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.InlineCodeData) data
        (fun _ => s!"Malformed foreign code data: {data}")
      | pure none
    registerForeignPanelTraverse id "--informal-foreign-code"
      cdata.label cdata.origin cdata.language cdata.role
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
      let panelHeader := foreignPanelHeader s cdata.label cdata.displayLanguage
      let panelBody ←
        if blocks.isEmpty then
          pure <| Informal.ForeignCode.renderFallbackHtml cdata
        else
          .seq <$> blocks.mapM goB
      pure <| mkCodePanel panelHeader s!"{cdata.displayLanguage} code for {cdata.label}"
        .empty panelBody attrs (folded := cdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

@[block_extension Block.informalForeignSourceExcerpt]
public def Block.informalForeignSourceExcerpt.descr : BlockDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _ _ _ := pure none
  toTeX := some <| fun _goI goB _ _ blocks => .seq <$> blocks.mapM goB
  toHtml := some <| fun _goI goB _ _ blocks => .seq <$> blocks.mapM goB

private def splitSourceExcerptBlocks (blocks : Array (Verso.Doc.Block Manual)) :
    Option (Verso.Doc.Block Manual) × Array (Verso.Doc.Block Manual) :=
  match blocks.toList with
  | (Verso.Doc.Block.other container children) :: rest =>
    if container.name == ``Block.informalForeignSourceExcerpt then
      (some (Verso.Doc.Block.other container children), rest.toArray)
    else
      (none, blocks)
  | _ => (none, blocks)

@[block_extension Block.informalForeignSource]
public def Block.informalForeignSource.descr : BlockDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some sdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalSourceData) data
        (fun _ => s!"Malformed foreign source data: {data}")
      | pure none
    registerForeignPanelTraverse id "--informal-foreign-source"
      sdata.label sdata.origin sdata.language sdata.role
  toTeX := some <| fun _goI goB _id data blocks => do
      let some sdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalSourceData) data
          (fun _ => s!"Malformed foreign source data: {data}")
        | pure .empty
      let title := s!"{sdata.displayLanguage} source ({sdata.targetSummary}) for {sdata.label}"
      let (excerptBlock?, authoredBlocks) := splitSourceExcerptBlocks blocks
      let excerptTeX ← match excerptBlock? with
        | some excerptBlock => goB excerptBlock
        | none => pure <| .seq #[.command "texttt" #[] #[.text sdata.targetSummary], .raw "\\par\n"]
      let authoredTeX ← authoredBlocks.mapM goB
      pure <| Informal.TeX.boldHeadingBlocks title (#[excerptTeX] ++ authoredTeX)
  extraCss := foreignCodeAssetBundle.css
  extraJs := foreignCodeAssetBundle.js
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _goI goB id data blocks => do
      let some sdata ← ExtensionDecode.decode? (α := Informal.ForeignCode.ExternalSourceData) data
          (fun _ => s!"Malformed foreign source data: {data}")
        | pure .empty
      let s ← HtmlT.state
      let attrs := s.htmlId id
      let panelHeader := foreignPanelHeader s sdata.label sdata.displayLanguage
      let (excerptBlock?, authoredBlocks) := splitSourceExcerptBlocks blocks
      let excerptHtml ← match excerptBlock? with
        | some excerptBlock => goB excerptBlock
        | none => pure <| Informal.ForeignCode.renderExternalSourceFallbackHtml sdata
      let bodyHtml ←
        if authoredBlocks.isEmpty then
          pure Verso.Output.Html.empty
        else
          let rendered ← Verso.Output.Html.seq <$> authoredBlocks.mapM goB
          pure <| Lean.Html.element "div" #[("class", "bp_foreign_source_body")] rendered
      pure <| mkCodePanel panelHeader
        s!"{sdata.displayLanguage} source ({sdata.targetSummary}) for {sdata.label}"
        .empty (excerptHtml ++ bodyHtml) attrs (folded := sdata.foldCodeBlock)
        (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

end Informal
