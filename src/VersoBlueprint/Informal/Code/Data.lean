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
private def inlineCodeOrigin (cdata : InlineCodeData) : IO Output.Html := do
  let locations := cdata.declarations.filterMap (·.sourceLocation.location)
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
      let declarations := cdata.declarations
      if !declarations.isEmpty then
        let previewKey := Informal.TraversalIndex.LeanCodePreviews.lookupInlineKey cdata.blockId
        let sourceLocation :=
          match declarations[0]? with
          | some decl => decl.sourceLocation
          | none =>
              Informal.Data.SourceLocationResult.unavailable
                "inline Lean preview source location unavailable"
        let previewData := toJson
          (LeanCodePreview.Entry.ofInlineBlocks cdata.blockId cdata.label previewBlocks sourceLocation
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
      let cdata := match Informal.TraversalIndex.Nodes.node? s label with
        | some node => cdata.withCapturedStatuses node.literateDeclarations
        | none => cdata
      let attrs := s.htmlId id
      let panelHeader :=
        match Informal.TraversalIndex.Nodes.display? s label with
        | some display => codePanelHeader display
        | none => fallbackCodePanelHeader
      let getDeclHref (decl : Name) : Option String :=
        Resolve.resolveInlineLeanDeclHref? s decl
      let panelSummary :=
        renderPanelIndicator label
          (CodeSummary.ComputedData.ofInlineBlocks #[cdata])
          getDeclHref
      let panelAttrs := attrs.push ("data-bp-proof-fold", if foldProofs then "on" else "off")
      let origin ← inlineCodeOrigin cdata
      let code : Output.Html := .seq (← blocks.mapM goB)
      let panelBody := html%{
        <div class="bp_inline_code_rows">
          <div class="bp_inline_code_body">{code}</div>
          <span class="bp_inline_code_end">{origin}</span>
        </div>
      }
      pure <| mkCodePanel panelHeader panelSummary.summaryTitle panelSummary.indicator panelBody panelAttrs
        (folded := foldCodeBlock) (partJoin := Informal.TraversalIndex.BlockPartJoins.joinOf s id)

inductive ExternalMarkupDisplayMode where
  | hidden
  | summary
  | source
deriving Repr, Inhabited, BEq, ToJson, FromJson, Quote

def ExternalMarkupDisplayMode.parse? (raw : String) : Option ExternalMarkupDisplayMode :=
  match raw.trimAscii.toString.toLower with
  | "hidden" | "hide" | "none" => some .hidden
  | "summary" | "metadata" => some .summary
  | "source" | "raw" => some .source
  | _ => none

register_option verso.blueprint.externalMarkup.display : String := {
  defValue := "hidden"
  descr := "Default display mode for external markup blocks: `hidden` (default), `summary`, or `source`"
}

def ExternalMarkupDisplayMode.fromOptions (opts : Lean.Options) : ExternalMarkupDisplayMode :=
  match ExternalMarkupDisplayMode.parse? (verso.blueprint.externalMarkup.display.get opts) with
  | some mode => mode
  | none => .hidden

structure ExternalMarkupBlockData where
  label : Data.Label
  markup : Data.ExternalMarkup
  display : ExternalMarkupDisplayMode := .hidden
deriving Repr, Inhabited, FromJson, ToJson, Quote

block_extension Block.externalMarkup (data : ExternalMarkupBlockData) where
  data := toJson data
  usePackages := Informal.TeX.standardMathUsePackages
  traverse id data _contents := do
    let some cdata ← ExtensionDecode.decode? (α := ExternalMarkupBlockData) data
        (fun _ => s!"Malformed external markup data: {data}")
      | pure none
    let existingData := (Informal.TraversalIndex.ExternalMarkup.data? (← get) cdata.label).getD {
      label := cdata.label
    }
    let existing := existingData.markup
    match existing.find? cdata.markup.language cdata.markup.slot with
    | some value =>
        unless value == cdata.markup.value do
          Verso.reportError s!"Label {cdata.label} already has associated {cdata.markup.language} external markup in slot '{cdata.markup.slot}'"
    | none =>
      let updated : Data.ExternalMarkupData := {
        existingData with
        label := cdata.label
        markup := existing.insert cdata.markup
      }
      modify fun s => Informal.TraversalIndex.ExternalMarkup.saveId s cdata.label id
      modify fun s => Informal.TraversalIndex.ExternalMarkup.saveData s cdata.label (toJson updated)
    pure none
  toTeX :=
    open Verso.Output.TeX in
    some <| fun _goI _goB _id data _blocks => do
      let .ok cdata := fromJson? (α := ExternalMarkupBlockData) data
        | Verso.reportError s!"Malformed external markup data in Block.externalMarkup.toTeX: {data}"
          pure .empty
      let summary := ExternalMarkupView.displaySummary cdata.markup
      match cdata.display with
      | .hidden => pure .empty
      | .summary => pure <| .text summary
      | .source =>
        pure <| Informal.TeX.verbatimBlock summary cdata.markup.raw
  extraCss := ({} : Std.HashSet CSS)
  extraJs := ([] : List String)
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _goI _goB _id data _blocks => do
      let some cdata ← ExtensionDecode.decode? (α := ExternalMarkupBlockData) data
          (fun _ => s!"Malformed external markup data: {data}")
        | pure .empty
      pure <|
        match cdata.display with
        | .hidden => .empty
        | .summary => ExternalMarkupView.summaryHtml (ExternalMarkupView.displaySummary cdata.markup)
        | .source => ExternalMarkupView.sourceDetailsHtml cdata.markup

end Informal
