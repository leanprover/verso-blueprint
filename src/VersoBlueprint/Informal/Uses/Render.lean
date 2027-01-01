/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Commands.Assets
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.CodeSummary
public import VersoBlueprint.Informal.Reference
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Lib.HoverRender
public import VersoBlueprint.Lib.PreviewResources
public import VersoBlueprint.RenderingResolution
public import VersoBlueprint.TeX
public import VersoBlueprint.TraversalIndex

public section

open Verso Doc Elab
open Verso.Genre Manual
open Lean

namespace Informal

def usesAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Commands.previewPanelAssetBundle

/-- A prose reference previews its target block, named and marked as its heading is: the
popup's header is the target itself, linked, with its label in the tooltip. Native HTML and
typed preview bodies emit the same trigger. -/
def RenderingResolution.Reference.previewTarget
    (reference : RenderingResolution.Reference) (state : TraverseState) (label : Data.Label)
    (key : PreviewKey) : HoverRender.InlinePreviewTarget :=
  let status? := (Informal.TraversalIndex.Nodes.capturedData? state label).map fun data =>
    let visual := CodeSummary.blockStatusVisual data
    (visual.symbol, visual.classSuffix, visual.meaning)
  { lookupKey := toString key
    title := reference.title
    headerLabel? := some (Data.Label.publicString label)
    headerHref? := reference.href
    status? }

/-- The ordinary link is independent of preview availability. -/
def RenderingResolution.Reference.link (reference : RenderingResolution.Reference)
    (label : Data.Label) : VersoBlueprint.PreviewBody.ResolvedReference where
  label := label.toString (escape := false)
  href := reference.href

open Verso.Doc.Html in
/-- Render authored references with checked semantics and the selected output's
preview availability. Direct rendering retains traversal candidates by default. -/
private def informalReferenceToHtml (renderPreview : PreviewResources.Render := PreviewResources.immediate) :
    InlineToHtml Manual (ReaderT Multi.AllRemotes (ReaderT ExtensionImpls (BuildLogT IO))) :=
    fun goI _id data inlines => do
      let some { label } ← ExtensionDecode.decode? (α := InlineData) data
          (fun _ => "Malformed data in Inline.informal.toHtml")
        | pure .empty
      let state ← HtmlT.state
      let some reference ← ExtensionDecode.report? (RenderingResolution.reference state label)
        | pure .empty
      let content ← if inlines.isEmpty then pure #[.text reference.title] else inlines.mapM goI
      let link := reference.link label
      return PreviewResources.select renderPreview reference.previewKeys
        (fun key => HoverRender.referenceHtml
          { link with trigger := (reference.previewTarget state label key).attrs } content)
        (fun _ => HoverRender.referenceHtml link content) (defaultOnly := true)

@[inline_extension Inline.informal]
public def Inline.informal.descr : InlineDescr where
  usePackages := Informal.TeX.standardMathUsePackages
  traverse _id data _contents := do
    let some reference ← ExtensionDecode.decode? (α := InlineData) data
        (fun _ => s!"Malformed data in Inline.informal traversal: {data}")
      | pure none
    if let .error message := TraversalIndex.Nodes.required (← get) reference.label then
      Verso.reportError message
    pure none
  extraCss := usesAssetBundle.css
  extraJs := usesAssetBundle.js
  toHtml := some (informalReferenceToHtml PreviewResources.immediate)
  toTeX :=
    open Verso.Output.TeX in
    some <| fun goI _id data inlines => do
      let .ok inlineData := fromJson? (α := InlineData) data
        | Verso.reportError s!"Malformed data in Inline.informal.toTeX: {data}"
          pure .empty
      let some reference ← ExtensionDecode.report?
          (RenderingResolution.reference (← Verso.Doc.TeX.state) inlineData.label)
        | pure .empty
      if inlines.isEmpty then
        pure <| .text reference.title
      else
        inlines.mapM goI

/-- Bind the standard reference HTML renderer's presentation hook.
Traversal validation, TeX, and the other supplied extension hooks are retained. -/
def Inline.withPreviewRendering (impls : ExtensionImpls)
    (renderPreview : PreviewResources.Render) : ExtensionImpls :=
  match impls.getInline? ``Inline.informal with
  | none => impls
  | some descriptor =>
    impls.insertInline ``Inline.informal
      { descriptor with toHtml := some (informalReferenceToHtml renderPreview) }

/-- Resolve authored page references immediately against prepared resources. -/
def Inline.withPreviewAvailability (impls : ExtensionImpls)
    (available : PreviewKey → Bool) : ExtensionImpls :=
  Inline.withPreviewRendering impls (PreviewResources.immediate available)

end Informal
