/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias, David Thrane Christiansen
-/

module

-- Narrow authoring facade for Blueprint chapters and formalization modules.
-- Exports directives, attributes, AST constructors, expanders, Lean code blocks,
-- macros, and math linting without site renderers, page browser assets, or the
-- Infoview widget. Default `import VersoBlueprint` re-exports `Authoring` plus
-- `Widget`; site modules (`<Lib>/Site.lean` and `#blueprint_build default`)
-- import `VersoBlueprint.Site`.

public import Lean.Elab.InfoTree.Types

public import VersoManual

public import VersoBlueprint.Data
public import VersoBlueprint.DeclarationRoles
public import VersoBlueprint.ProvedStatus
public import VersoBlueprint.Process
public import VersoBlueprint.Progress
public import VersoBlueprint.Git
public import VersoBlueprint.Html
public import VersoBlueprint.RuntimeCache
public import VersoBlueprint.ExternalRefSnapshot
public import VersoBlueprint.Macros
public import VersoBlueprint.Math
public import VersoBlueprint.ForeignCode
public import VersoBlueprint.Source
public import VersoBlueprint.Environment
public import VersoBlueprint.DependencyAnalysis
public import VersoBlueprint.Attribute
public import VersoBlueprint.Cite
public import VersoBlueprint.Commands.Graph
public import VersoBlueprint.Commands.Summary
public import VersoBlueprint.Commands.Progress
public import VersoBlueprint.Commands.Bibliography
public import VersoBlueprint.Informal.Block.Config
public import VersoBlueprint.Informal.Code
public import VersoBlueprint.Informal.ForeignCodeBlock
public import VersoBlueprint.Informal.Block
public import VersoBlueprint.Informal.MetadataView
public import VersoBlueprint.Informal.LeanCodePreviewKey
public import VersoBlueprint.Informal.GroupData
public import VersoBlueprint.Informal.Group
public import VersoBlueprint.Informal.Author
public import VersoBlueprint.Informal.Tag
public import VersoBlueprint.Informal.Uses
public import VersoBlueprint.ExternalDeclRender
public import VersoBlueprint.DeclSnippet
public import VersoBlueprint.Lean
public import VersoBlueprint.LabelNameParsing
public import VersoBlueprint.LeanNameParsing
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Graft
public import VersoBlueprint.ModuleInclude
public import VersoBlueprint.Profiling

set_option doc.verso true
