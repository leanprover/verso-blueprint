/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Data
public import VersoBlueprint.Informal.Block.Model
public import VersoBlueprint.Informal.Block.Render
public import VersoBlueprint.Informal.ExternalMarkupRender

public section

namespace Informal.PreviewManifest

open Verso.Genre Manual

/-- Preserve the structure until the same finalization pass as other excerpts. -/
def renderExternalMarkupEntryHtml
    (cfg : Informal.ExternalMarkupRender.Config)
    (blockData : Informal.BlockData)
    (heading : BlockHeading)
    (selectedMarkup : Informal.Data.ExternalMarkup)
    (headerMarkup : Array Informal.Data.ExternalMarkup := #[selectedMarkup])
    (sourceRefs : Array Informal.Source.Ref := #[])
    (sourceDocuments : Array Informal.Source.Document := #[]) : Option Verso.Output.Html := do
  let content ← Informal.ExternalMarkupRender.content? cfg selectedMarkup
  return Informal.renderInformalBlockModel {
    data := blockData
    context := Informal.InformalBlockRenderContext.forBlock blockData heading
      (attrs := Informal.ExternalMarkupRender.sourceBackedAttrs selectedMarkup)
      (headerExtras := {
        markup? := Informal.renderExternalMarkupHeaderExtra? headerMarkup
      })
      (sourceRefs := sourceRefs)
      (sourceDocuments := sourceDocuments)
    content
    wrapperClass? := some "bp_preview_data_node_blueprint bp_external_markup_node"
  }

end Informal.PreviewManifest
