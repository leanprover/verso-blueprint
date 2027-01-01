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

/-- The heading and ordinary link are independent of which candidate has a
body. Keep the semantic status and keys until the site chooses a preview. -/
structure RenderingResolution.ReferencePresentation extends RenderingResolution.Reference where
  label : Data.Label
  status : StatusKeyEntry

def RenderingResolution.referencePresentation (state : TraverseState) (label : Data.Label) :
    Except String RenderingResolution.ReferencePresentation := do
  let data ← RenderingResolution.canonical state label
  return { RenderingResolution.referenceOfData state data with
    label, status := CodeSummary.blockStatusVisual data }

/-- Lower only the selected key to trigger attributes. The heading follows
the same link on a page, in a prose excerpt and in a declaration docstring. -/
def RenderingResolution.ReferencePresentation.resolve
    (ref : RenderingResolution.ReferencePresentation) (key? : Option PreviewKey) :
    VersoBlueprint.PreviewBody.ResolvedReference where
  label := ref.label.toString (escape := false)
  href := ref.href
  trigger := match key? with
    | none => #[]
    | some key =>
      let target : HoverRender.InlinePreviewTarget := {
        lookupKey := key.value
        title := ref.title
        headerLabel? := some (Data.Label.publicString ref.label)
        headerHref? := ref.href
        status? := some (ref.status.symbol, ref.status.classSuffix, ref.status.meaning) }
      target.attrs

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
      let some reference ← ExtensionDecode.report? (RenderingResolution.referencePresentation state label)
        | pure .empty
      let content ← if inlines.isEmpty then pure #[.text reference.title] else inlines.mapM goI
      let render := fun key? => HoverRender.referenceHtml (reference.resolve key?) content
      return PreviewResources.select renderPreview reference.previewKeys
        (fun key => render (some key)) (fun _ => render none) (defaultOnly := true)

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
