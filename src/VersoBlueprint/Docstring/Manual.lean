/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Verso.Output.Html.Markdown
public import VersoBlueprint.Docstring.Compiled
public import VersoBlueprint.Informal.Reference
public import VersoBlueprint.Math

public section

namespace Informal.Docstring

open Lean

abbrev ManualInline := Verso.Doc.Inline Verso.Genre.Manual
abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

open Verso Doc Elab
open Verso.Genre Manual

open Verso.Output.Html.Markdown (attrText plain)

/-- Mirror Verso's private Markdown scheme detection, including its treatment
of ASCII whitespace and controls. -/
private def urlScheme? (url : String) : Option String :=
  let compact := url.toList.filter (·.toNat > 0x20)
  let scheme := compact.takeWhile (fun c => c != ':' && c != '/' && c != '?' && c != '#')
  if compact[scheme.length]? == some ':' then some (String.ofList scheme).toLower else none

private def linkSchemes : List String := ["http", "https", "mailto"]
private def imageSchemes : List String := linkSchemes ++ ["data"]

private def allowedUrl? (schemes : List String) (url : String) : Option String :=
  if (urlScheme? url).all schemes.contains then some url else none

structure ExternalImage where
  url : String
  alt : String
  deriving FromJson, ToJson

-- LaTeX cannot load these URLs as local files.
inline_extension Inline.bpExternalImage (image : ExternalImage) where
  data := toJson image
  traverse := fun _ _ _ => pure none
  toHtml := some <| fun _go _id data _contents => do
    let some { url, alt } ← ExtensionDecode.decode? (α := ExternalImage) data
        (fun error => s!"Malformed docstring image: {error}")
      | pure .empty
    pure (.element "img" #[("src", url), ("alt", alt)] .empty)
  toTeX := some <| fun _go _id data _contents => do
    let some image ← ExtensionDecode.decode? (α := ExternalImage) data
        (fun error => s!"Malformed docstring image: {error}")
      | pure .empty
    pure (.text (if image.alt.trimAscii.isEmpty then "[image]" else image.alt))

private def isPlainLocalImagePath (url : String) : Bool :=
  let compact := url.toList.filter (·.toNat > 0x20)
  !compact.isEmpty &&
    !(compact[0]? == some '/' && compact[1]? == some '/') &&
    !compact.contains '?' && !compact.contains '#'

private def docstringImage? (alt url : String) : Option ManualInline :=
  match urlScheme? url with
  | none =>
    if isPlainLocalImagePath url then
      some (.image alt url)
    else
      some (.other (Inline.bpExternalImage { url, alt }) #[])
  | some scheme => if imageSchemes.contains scheme then
      some (.other (Inline.bpExternalImage { url, alt }) #[])
    else none

private partial def versoInlineToManual : Lean.Doc.Inline Lean.ElabInline → ManualInline
  | .text s => .text s
  | .emph content => .emph (content.map versoInlineToManual)
  | .bold content => .bold (content.map versoInlineToManual)
  | .code s => .code s
  | .math mode s => Informal.Math.bpMathInline { mode, source := s }
  | .linebreak s => .linebreak s
  | .link content url => .link (content.map versoInlineToManual) url
  | .footnote name content => .footnote name (content.map versoInlineToManual)
  | .image alt url => (docstringImage? alt url).getD (.text (if alt.isEmpty then url else alt))
  | .concat content => .concat (content.map versoInlineToManual)
  | .other extension children => Id.run do
    let content := children.map versoInlineToManual
    if let .custom payload := extension then
      if let some reference := payload.get? Reference then
        return nodeReference (reference.target.elim id (·.label))
          (if reference.hasCustomText then content else #[])
    return .concat content

private partial def versoBlockToManual : Lean.Doc.Block Lean.ElabInline Lean.ElabBlock → ManualBlock
  | .para contents => .para (contents.map versoInlineToManual)
  | .code content => .code content
  | .ul items => .ul (items.map fun item => ⟨item.contents.map versoBlockToManual⟩)
  | .ol start items => .ol start (items.map fun item => ⟨item.contents.map versoBlockToManual⟩)
  | .dl items => .dl (items.map fun item =>
    ⟨item.term.map versoInlineToManual, item.desc.map versoBlockToManual⟩)
  | .blockquote items => .blockquote (items.map versoBlockToManual)
  | .concat content | .other _ content => .concat (content.map versoBlockToManual)

private partial def partToManualBlocks
    (part : Lean.Doc.Part Lean.ElabInline Lean.ElabBlock Empty) : Array ManualBlock :=
  let title := if part.title.isEmpty then #[] else #[.para #[.bold (part.title.map versoInlineToManual)]]
  title ++ part.content.map versoBlockToManual ++ part.subParts.flatMap partToManualBlocks

private partial def markdownInlineToManual : MD4Lean.Text → ManualInline
  | .normal text | .softbr text | .html text => .text text
  | .nullchar => .text "�"
  | .br text => .linebreak text
  | .entity entity => .text (Verso.Output.Html.decodeEntity? entity |>.getD entity)
  | .em children => .emph (children.map markdownInlineToManual)
  | .strong children => .bold (children.map markdownInlineToManual)
  | .del children | .u children | .wikiLink _ children => .concat (children.map markdownInlineToManual)
  | .a href _ _ children =>
    let label := children.map markdownInlineToManual
    match allowedUrl? linkSchemes (attrText href) with
    | some url => .link label url
    | none => .concat label
  | .img src _ alt =>
    let source := attrText src
    match docstringImage? (plain alt) source with
    | some image => image
    | none => if alt.isEmpty then .text source else .concat (alt.map markdownInlineToManual)
  | .code text => .code (String.join text.toList)
  | .latexMath text => Informal.Math.bpMathInline { mode := .inline, source := String.join text.toList }
  | .latexMathDisplay text => Informal.Math.bpMathInline { mode := .display, source := String.join text.toList }

private partial def markdownBlockToManual : MD4Lean.Block → ManualBlock
  | .p children => .para (children.map markdownInlineToManual)
  | .header level children =>
    let title := children.map markdownInlineToManual
    .para #[if level == 1 then .bold title else .emph title]
  | .ul _ _ items => .ul (items.map fun item => ⟨item.contents.map markdownBlockToManual⟩)
  | .ol _ start _ items => .ol start (items.map fun item => ⟨item.contents.map markdownBlockToManual⟩)
  | .blockquote children => .blockquote (children.map markdownBlockToManual)
  | .code _ _ _ lines => .code (String.join lines.toList)
  | .html lines => .para #[.text (String.join lines.toList)]
  | .hr => .para #[.text "---"]
  | .table head rows =>
    .concat <| (#[head] ++ rows).map fun row =>
      let cells : List ManualInline := row.toList.map fun cell => .concat (cell.map markdownInlineToManual)
      .para (cells.intersperse (.text " | ")).toArray

/-- Convert compiled documentation to Manual blocks, retaining fallback content
for extensions without a Manual adapter. Project macros are installed by the renderer. -/
def manualBlocks : String ⊕ Lean.VersoDocString → Array ManualBlock
  | .inl doc => Id.run do
    let doc := doc.trimAscii.toString
    if doc.isEmpty then return #[]
    let some ast := Verso.Output.Html.Markdown.parse doc (math := true)
      | return #[.para #[.text doc]]
    return ast.blocks.map markdownBlockToManual
  | .inr doc =>
    doc.text.map versoBlockToManual ++ doc.subsections.flatMap partToManualBlocks

end Informal.Docstring
