/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, David Thrane Christiansen
-/

module

-- Blueprint library extending the Verso `Manual` genre.

public import Lean.Elab.InfoTree.Types

public import VersoManual

public import VersoBlueprint.Data
public import VersoBlueprint.ProvedStatus
public import VersoBlueprint.Process
public import VersoBlueprint.Git
public import VersoBlueprint.Html
public import VersoBlueprint.RuntimeCache
public import VersoBlueprint.ExternalRefSnapshot
public import VersoBlueprint.Macros
public import VersoBlueprint.Math
public import VersoBlueprint.Rust
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.Source
public import VersoBlueprint.Environment
public import VersoBlueprint.DependencyAnalysis
public import VersoBlueprint.Attribute
public import VersoBlueprint.Cite
public import VersoBlueprint.Commands.Graph
public import VersoBlueprint.GraphApi
public import VersoBlueprint.Commands.Summary
public import VersoBlueprint.Commands.Bibliography
public import VersoBlueprint.Informal.Block.Assets
public import VersoBlueprint.Informal.Block.Config
public import VersoBlueprint.Informal.Code
public import VersoBlueprint.Informal.ForeignCodeBlock
public import VersoBlueprint.Informal.Block
public import VersoBlueprint.Informal.Block.RelatedPanel
public import VersoBlueprint.Informal.Block.Store
public import VersoBlueprint.Informal.Block.Traversal
public import VersoBlueprint.Informal.MetadataView
public import VersoBlueprint.Informal.LeanCodePreviewKey
public import VersoBlueprint.Informal.LeanCodePreview
public import VersoBlueprint.Informal.GroupData
public import VersoBlueprint.Informal.Group
public import VersoBlueprint.Informal.Author
public import VersoBlueprint.Informal.Uses
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprint.DeclSnippet
public import VersoBlueprint.Lean
public import VersoBlueprint.LabelNameParsing
public import VersoBlueprint.LeanNameParsing
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.PreviewManifest
public import VersoBlueprint.Site
public import VersoBlueprint.SiteBuild
public import VersoBlueprint.Graft
public import VersoBlueprint.ModuleInclude
public import VersoBlueprint.Resolve
public import VersoBlueprint.Rosetta
public import VersoBlueprint.TraversalIndex
public import VersoBlueprint.PageBehavior
public import VersoBlueprint.Profiling
public import VersoBlueprint.Widget

set_option doc.verso true
