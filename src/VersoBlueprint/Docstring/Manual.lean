/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual.Markdown
import VersoBlueprint.Docstring.Compiled
import VersoBlueprint.Informal.Reference
import VersoBlueprint.Math

namespace Informal.Docstring

open Lean

private abbrev ManualInline := Verso.Doc.Inline Verso.Genre.Manual
private abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

private partial def inlineToManual (hasPrelude : Bool) :
    Lean.Doc.Inline Lean.ElabInline → ManualInline
  | .text s => .text s
  | .emph content => .emph (content.map (inlineToManual hasPrelude))
  | .bold content => .bold (content.map (inlineToManual hasPrelude))
  | .code s => .code s
  | .math mode s => Informal.Math.projectMathInline mode s hasPrelude
  | .linebreak s => .linebreak s
  | .link content url => .link (content.map (inlineToManual hasPrelude)) url
  | .footnote name content => .footnote name (content.map (inlineToManual hasPrelude))
  | .image alt url => .image alt url
  | .concat content => .concat (content.map (inlineToManual hasPrelude))
  | .other extension children => Id.run do
    let content := children.map (inlineToManual hasPrelude)
    if let .custom payload := extension then
      if let some reference := payload.get? Reference then
        return nodeReference (reference.target.elim id (·.label))
          (if reference.hasCustomText then content else #[])
    return .concat content

private partial def blockToManual (hasPrelude : Bool) :
    Lean.Doc.Block Lean.ElabInline Lean.ElabBlock → ManualBlock
  | .para contents => .para (contents.map (inlineToManual hasPrelude))
  | .code content => .code content
  | .ul items => .ul (items.map fun item => ⟨item.contents.map (blockToManual hasPrelude)⟩)
  | .ol start items => .ol start (items.map fun item => ⟨item.contents.map (blockToManual hasPrelude)⟩)
  | .dl items => .dl (items.map fun item =>
    ⟨item.term.map (inlineToManual hasPrelude), item.desc.map (blockToManual hasPrelude)⟩)
  | .blockquote items => .blockquote (items.map (blockToManual hasPrelude))
  -- Extensions without a Manual adapter retain their converted child content.
  | .concat content | .other _ content => .concat (content.map (blockToManual hasPrelude))

private partial def partToManualBlocks (hasPrelude : Bool)
    (part : Lean.Doc.Part Lean.ElabInline Lean.ElabBlock Empty) : Array ManualBlock :=
  let title := if part.title.isEmpty then #[] else #[.para #[.bold (part.title.map (inlineToManual hasPrelude))]]
  title ++ part.content.map (blockToManual hasPrelude) ++ part.subParts.flatMap (partToManualBlocks hasPrelude)

/-- Convert compiled documentation to Manual blocks, retaining fallback content
for extensions without a Manual adapter. Project macros are installed by the renderer. -/
def manualBlocks (texPrelude : String) : String ⊕ Lean.VersoDocString → Array ManualBlock
  | .inl doc => Id.run do
    let doc := doc.trimAscii.toString
    if doc.isEmpty then return #[]
    let fallback : Array ManualBlock := #[.para #[.text doc]]
    let some ast := MD4Lean.parse doc | return fallback
    let blocks := ast.blocks.mapM fun block =>
      Verso.Genre.Manual.Markdown.blockFromMarkdown' block
        (handleHeaders := Verso.Genre.Manual.Markdown.strongEmphHeaders')
    return blocks.toOption.getD fallback
  | .inr doc =>
    let hasPrelude := !texPrelude.isEmpty
    doc.text.map (blockToManual hasPrelude) ++ doc.subsections.flatMap (partToManualBlocks hasPrelude)

end Informal.Docstring
