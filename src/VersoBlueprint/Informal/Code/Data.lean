/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block
public import VersoBlueprint.Informal.Block.Common
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.LeanCodePreview
public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Informal.ExternalMarkupView
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Source.Resolution
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

open Verso Doc Elab
open Verso.Genre Manual
open Lean

namespace Informal
open CodeSummary

private partial def previewCodeBlocks
    (id : Verso.Multi.InternalId)
    (blocks : Array (Verso.Doc.Block Verso.Genre.Manual)) :
    Array (Verso.Doc.Block Verso.Genre.Manual) :=
  blocks.foldl (init := #[]) fun acc block =>
    acc ++
      match block with
      | .concat contents =>
        previewCodeBlocks id contents
      | .other container contents =>
        if LeanCodePreview.isLeanBlock container then
          #[.other { container with id := some id } contents]
        else if contents.isEmpty then
          #[block]
        else
          previewCodeBlocks id contents
      | _ =>
        #[block]

/-- The origin of code written in the blueprint: "source", linked to the block's pinned lines in
the blueprint's own file. -/
private def inlineCodeOrigin (cdata : InlineCodeData) (decls : LiterateDeclarations) :
    IO Output.Html := do
  let locations := decls.declarations.filterMap (·.sourceLocation.location)
  let locations := if locations.isEmpty then cdata.sourceLocation.location.toArray else locations
  let some first := locations[0]? | return .empty
  let startLine := locations.foldl (fun line loc => min line loc.range.start.line) first.range.start.line
  let endLine := locations.foldl (fun line loc => max line loc.range.end.line) first.range.end.line
  let fragment := if endLine > startLine then s!"#L{startLine + 1}-L{endLine + 1}" else s!"#L{startLine + 1}"
  let wsRoot ← IO.currentDir
  let (path, absPath) ← match cdata.sourceModule? with
    | some mod =>
        let some abs ← SourceResolution.resolveOwnedModuleSourceFile? mod (System.FilePath.mk first.path)
          | return .empty
        let some rel ← SourcePath.relativizeWorkspacePath? wsRoot abs | return .empty
        pure (rel, abs)
    | none =>
        let some rel ← SourcePath.relativizeWorkspacePath? wsRoot (System.FilePath.mk first.path)
          | return .empty
        pure (rel, wsRoot / rel)
  let href? := (← RuntimeCache.pinnedUrl? absPath).map (· ++ fragment)
  return codeOriginHtml "source" path href?

block_extension Block.informalCode (data : InlineCodeData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := InlineCodeData) data
        (fun _ => s!"Malformed data: {data}")
      | pure none
    if let .some _d := Informal.TraversalIndex.InlineCode.object? (← get) cdata.blockId then
      pure none
    else
      let previewBlocks := previewCodeBlocks id _contents
      if !cdata.declNames.isEmpty then
        let previewKey := Informal.TraversalIndex.LeanCodePreviews.lookupInlineKey cdata.blockId
        let previewData := toJson
          (LeanCodePreview.Entry.ofInlineBlocks cdata.blockId cdata.label previewBlocks cdata.sourceLocation
            (sourceModule? := cdata.sourceModule?))
        let existingPreview? := Informal.TraversalIndex.LeanCodePreviews.object? (← get) previewKey
        modify fun s => Informal.TraversalIndex.LeanCodePreviews.saveData s previewKey previewData
        if existingPreview?.isNone then
          let path ← (·.path) <$> read
          let _ ← Verso.Genre.Manual.externalTag id path s!"--lean-code-preview-{previewKey}"
          modify fun s => Informal.TraversalIndex.LeanCodePreviews.saveId s previewKey id
      let path ← (·.path) <$> read
      let _ ← Verso.Genre.Manual.externalTag id path s!"--informal-code-{cdata.blockId}"
      modify λ s => Informal.TraversalIndex.InlineCode.saveId s cdata.blockId id
      modify λ s => Informal.TraversalIndex.InlineCode.saveData s cdata
      pure none
  toTeX := some <| fun _goI goB _id data blocks => do
      let title ←
        match fromJson? (α := InlineCodeData) data with
        | .ok cdata => pure s!"Lean code for {cdata.label}"
        | .error err =>
          Verso.reportError s!"Malformed data in Block.informalCode.toTeX ({err}): {data}"
          pure "Lean code"
      let body ← blocks.mapM goB
      pure <| Informal.TeX.boldHeadingBlocks title body
  extraCss := Informal.Block.Assets.codeCssAssets
  extraJs := ([] : List String)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI goB id data blocks => do
      let some cdata ← ExtensionDecode.decode? (α := InlineCodeData) data
          (fun _ => s!"Malformed data: {data}")
        | pure .empty
      let { label, foldCodeBlock, foldProofs, .. } := cdata
      let s ← HtmlT.state
      let decls := match Informal.TraversalIndex.Nodes.node? s label with
        | some node => node.literateDeclarations.forNames cdata.declNames
        | none => {}
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s label with
        | some display => codePanelHeader display
        | none => fallbackCodePanelHeader
      let getDeclHref (decl : Name) : Option String :=
        Resolve.resolveInlineLeanDeclHref? s decl
      let panelSummary :=
        renderPanelIndicator label
          { source := ({ literateDeclarations := decls } : BlockCodeData).nonempty?, inlineBlocks := #[cdata] }
          getDeclHref
      let panelAttrs := attrs.push ("data-bp-proof-fold", if foldProofs then "on" else "off")
      let origin ← inlineCodeOrigin cdata decls
      let code : Output.Html := .seq (← blocks.mapM goB)
      let panelBody := html%{
        <div class="bp_inline_code_rows">
          <div class="bp_inline_code_body">{code}</div>
          <span class="bp_inline_code_end">{origin}</span>
        </div>
      }
      pure <| mkCodePanel panelHeader panelSummary.summaryTitle panelSummary.indicator panelBody panelAttrs
        (folded := foldCodeBlock) (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

private def ExternalMarkupBlockData.resolve (data : ExternalMarkupBlockData) (state : TraverseState) :
    Except String Data.ExternalMarkup := do
  let node ← TraversalIndex.Nodes.required state data.label
  let some original := data.key.find? node.originals
    | throw s!"Missing {data.key.language} original in slot '{data.key.slot}' for {data.label}"
  return original

block_extension Block.externalMarkup (data : ExternalMarkupBlockData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := ExternalMarkupBlockData) data
        (fun _ => s!"Malformed external markup data: {data}")
      | pure none
    modify fun s => TraversalIndex.ExternalMarkup.saveAnchor s cdata.label cdata.key id
    pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _goI _goB _id data _blocks => do
      let .ok cdata := fromJson? (α := ExternalMarkupBlockData) data
        | Verso.reportError s!"Malformed external markup data in Block.externalMarkup.toTeX: {data}"
          pure .empty
      let some markup ← ExtensionDecode.report? (cdata.resolve (← Verso.Doc.TeX.state))
        | pure .empty
      let summary := ExternalMarkupView.displaySummary markup
      match cdata.display with
      | .hidden => pure .empty
      | .summary => pure <| .text summary
      | .source =>
        pure <| Informal.TeX.verbatimBlock summary markup.raw
  extraCss := ({} : Std.HashSet CSS)
  extraJs := ([] : List String)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI _goB _id data _blocks => do
      let some cdata ← ExtensionDecode.decode? (α := ExternalMarkupBlockData) data
          (fun _ => s!"Malformed external markup data: {data}")
        | pure .empty
      let some markup ← ExtensionDecode.report? (cdata.resolve (← HtmlT.state))
        | pure .empty
      pure <|
        match cdata.display with
        | .hidden => .empty
        | .summary => ExternalMarkupView.summaryHtml (ExternalMarkupView.displaySummary markup)
        | .source => ExternalMarkupView.sourceDetailsHtml markup

end Informal
