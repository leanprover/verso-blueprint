/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import Lean.DocString.Extension
public import VersoBlueprint.ConceptMetadata

public section

namespace Informal.Docstring

open Lean

/-- A prose link or a dependency, with fallback text for ordinary docstring consumers. -/
structure Reference where
  target : Data.Label ⊕ Data.UseRef
  /-- Empty authored text uses automatic Blueprint numbering when placed in a Manual. -/
  hasCustomText : Bool
deriving TypeName

inductive DirectDocstringIssue where
  | missing
  | ambiguous

/-- Read only direct compiled metadata for the given canonical declaration.
Inheritance and builtin or synthesized documentation use separate providers. -/
def directCompiled (env : Environment) (name : Name) :
    Except DirectDocstringIssue (String ⊕ Lean.VersoDocString) :=
  match Lean.docStringExt.find? (level := .server) env name,
      Lean.versoDocStringExt.find? (level := .server) env name with
  | some markdown, none => .ok (.inl markdown)
  | none, some verso => .ok (.inr verso)
  | none, none => .error .missing
  | some _, some _ => .error .ambiguous

def isNonEmpty : String ⊕ Lean.VersoDocString → Bool
  | .inl markdown => !markdown.trimAscii.isEmpty
  | .inr verso => !verso.text.isEmpty || !verso.subsections.isEmpty

def format : String ⊕ Lean.VersoDocString → Name
  | .inl _ => `markdown
  | .inr _ => `verso

private partial def collectInlineUses (uses : Array Data.UseRef) :
    Lean.Doc.Inline Lean.ElabInline → Array Data.UseRef
  | .emph children | .bold children | .concat children | .footnote _ children | .link children _ =>
    children.foldl collectInlineUses uses
  | .other extension children =>
    let uses := children.foldl collectInlineUses uses
    if let .custom payload := extension then
      if let some { target := .inr useRef, .. } := payload.get? Reference then
        uses.push useRef
      else uses
    else uses
  | _ => uses

private partial def collectBlockUses (uses : Array Data.UseRef) :
    Lean.Doc.Block Lean.ElabInline Lean.ElabBlock → Array Data.UseRef
  | .para children => children.foldl collectInlineUses uses
  | .ul items | .ol _ items =>
    items.foldl (fun uses item => item.contents.foldl collectBlockUses uses) uses
  | .dl items => items.foldl (fun uses item =>
    item.desc.foldl collectBlockUses (item.term.foldl collectInlineUses uses)) uses
  | .blockquote children | .concat children | .other _ children =>
    children.foldl collectBlockUses uses
  | .code _ => uses

private partial def collectPartUses (uses : Array Data.UseRef)
    (part : Lean.Doc.Part Lean.ElabInline Lean.ElabBlock Empty) : Array Data.UseRef :=
  part.subParts.foldl collectPartUses <|
    part.content.foldl collectBlockUses (part.title.foldl collectInlineUses uses)

/-- Extract dependencies in document order without rendering or parsing Markdown. -/
def directUses : String ⊕ Lean.VersoDocString → Array Data.UseRef
  | .inl _ => #[]
  | .inr doc => doc.subsections.foldl collectPartUses (doc.text.foldl collectBlockUses #[])

end Informal.Docstring
