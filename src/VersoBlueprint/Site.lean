/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

-- Stable site-entry-point import for project `<Lib>/Site.lean` modules and
-- `#blueprint_build default`: publicly exports `Informal.BlueprintCapture`,
-- `Informal.RenderModel`, `Informal.SiteBuild`,
-- `Informal.PreviewManifest.BlueprintExtraStep`,
-- `Informal.PreviewManifest.PreparedRendererState`, `Informal.buildSite`,
-- and registers all Blueprint Manual `@[block_extension]` / `@[inline_extension]`
-- descriptors so `extension_impls%` discovers them.

public import VersoManual
public import VersoBlueprint.RenderModel.Data
public import VersoBlueprint.RenderModel.Install
public import VersoBlueprint.PreviewManifest
public import VersoBlueprint.TraversalIndex
public import VersoBlueprint.Resolve
public import VersoBlueprint.GraphApi
public import VersoBlueprint.Graft.Render
public import VersoBlueprint.Graft.Extension
public import VersoBlueprint.Cite.Render
public import VersoBlueprint.Source.Render
public import VersoBlueprint.Math.Render
public import VersoBlueprint.Docstring.Render
public import VersoBlueprint.Commands.Bibliography.Render
public import VersoBlueprint.Commands.Graph.Render
public import VersoBlueprint.Commands.Summary.Sections
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block.RelatedPanel
public import VersoBlueprint.Informal.Block.Render
public import VersoBlueprint.Informal.Block.SiteRender
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.Block.Traversal
public import VersoBlueprint.Informal.Code.Render
public import VersoBlueprint.Informal.ForeignCodeBlock.Render
public import VersoBlueprint.Informal.Group.Render
public import VersoBlueprint.Informal.Uses.Render
public import VersoBlueprint.Rosetta
