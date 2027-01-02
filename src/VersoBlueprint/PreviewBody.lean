/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Vir.Compiler.Interface.JsonSafeReader
public import VersoBlueprint.Cite.Render
public import VersoBlueprint.DeclSnippet.Data
public import VersoBlueprint.Informal.Reference
public import VersoBlueprint.Informal.Uses.Render
public import VersoBlueprint.Lib.BrowserString
public import VersoBlueprint.Math.Data
public import VersoBlueprint.Math.Render
public import VersoBlueprint.PreviewRender
public import VersoBlueprint.RenderingResolution
public import VersoBlueprintRuntime.PreviewBody
public import VersoManual.Glossary
public import VersoManual.InlineLean
meta import Vir.Compiler.Interface.JsonSafeWriter
meta import Vir.Compiler.Interface.JsonSafeReader
meta import VersoBlueprintRuntime.PreviewBody

public section

/-!
# Typed preview bodies

The prose of a site preview as Manual blocks for the browser's Cast renderer.
Authored references and citations are resolved with the same resolvers and
availability rule as native HTML, so the two presentations agree.
-/

open Lean Verso Verso.Genre.Manual
open VersoBlueprint (ChunkLocator)
open VersoBlueprint.PreviewBody

namespace Informal.PreviewBody

-- The shared name must be the extension's own.
#guard mathExtension == ``Informal.Math.Inline.bpMath

abbrev ManualBodyChunk := BodyChunk PreviewSource.ManualBlock

run_elab do
  let chunk := Lean.mkConst ``Informal.PreviewBody.ManualBodyChunk
  Vir.Interface.JsonSafeWriter.generate `Informal.PreviewBody.encodeChunk chunk
  Vir.Interface.JsonSafeReader.generate `Informal.PreviewBody.readChunk chunk

/-- The Manual occurrence owns the ID. Its checked presentation needs no
traversal state and stores the candidate keys only once. -/
structure Prepared.Reference where
  id : Option Verso.Multi.InternalId
  presentation : RenderingResolution.ReferencePresentation

private def Prepared.Reference.finish (ref : Prepared.Reference) (available : PreviewKey → Bool) :
    Genre.Manual.Inline :=
  let resolved := ref.presentation.resolve (ref.presentation.previewKeys.find? available)
  { name := resolvedReferenceExtension, id := ref.id, data := toJson resolved }

/-- Only references need to wait for site selection. -/
abbrev Prepared.genre : Verso.Doc.Genre := { Genre.Manual with
  Inline := Genre.Manual.Inline ⊕ Prepared.Reference }

/-- A checked excerpt awaiting only the site's default preview keys. -/
structure Prepared where private mk ::
  private blocks : Array (Verso.Doc.Block Prepared.genre)

/-- Captured docstrings can contain arbitrary Manual extensions. Only lower
Blueprint references, preserving rich children and the code-style default label.
A declaration can also occur in a site without the referenced node. -/
def resolveDocstrings (state : TraverseState) (available : PreviewKey → Bool)
    (snippet : VersoBlueprint.DeclSnippet.ManualDeclSnippet) :
    VersoBlueprint.DeclSnippet.ManualDeclSnippet :=
  let resolve := Verso.Doc.Block.rewriteOther (genre1 := Genre.Manual) (genre2 := Genre.Manual)
    (fun visit ext children => Id.run do
      let body := children.map visit
      unless ext.name == ``Informal.Inline.informal do return .other ext body
      let .ok (data : InlineData) := fromJson? ext.data | return .concat body
      let content := if body.isEmpty then #[.code (data.label.toString (escape := false))] else body
      let .ok target := RenderingResolution.referencePresentation state data.label | return .concat content
      return .other (Prepared.Reference.finish ⟨ext.id, target⟩ available) content)
    (fun _ visit ext children => .other ext (children.map visit))
  let docs := fun blocks => Array.map resolve blocks
  { snippet with
    docstring? := snippet.docstring?.map docs
    sections := snippet.sections.map fun sec => { sec with
      members := sec.members.map fun member => { member with docstring? := member.docstring?.map docs } } }

/-- A citation as Manual inlines with ordinary bibliography links, in the shared layout. -/
private def cite {g : Verso.Doc.Genre} (state : TraverseState) (cfg : Cite.CiteInlineData)
    (note : Array (Verso.Doc.Inline g)) : Verso.Doc.Inline g :=
  let links := cfg.citations.map fun item =>
    let (text, href?) := item.reference state cfg.style
    match href? with
    | some href => #[Verso.Doc.Inline.link #[.text text] href]
    | none => #[.text text]
  .concat <| cfg.layout (fun text => #[.text text]) id links
    (if note.isEmpty then none else some note)

/-- A Verso section reference that traversal resolved within this site, as the plain
link Verso's own HTML renders. -/
private def sectionLink {g : Verso.Doc.Genre} (data : Json) (content : Array (Verso.Doc.Inline g)) :
    Except String (Verso.Doc.Inline g) := do
  unless (data.getObjVal? "remote").toOption.all (· == .null) do
    throw "a reference to another Verso site has no typed rendering"
  let destination ← data.getObjValAs? Verso.Multi.Link "resolvedDestination"
  return .link content destination.link

/-- A glossary term used on this site, as a link to its definition. A failed
lookup keeps the excerpt native, where Verso reports it with its location. -/
private def termLink {g : Verso.Doc.Genre} (state : TraverseState) (data : Json)
    (content : Array (Verso.Doc.Inline g)) : Except String (Verso.Doc.Inline g) := do
  let .arr #[.str key, _, .null] := data
    | throw "a term from another Verso site has no typed rendering"
  return .link content (← state.resolveDomainObject technicalTermDomain key).relativeLink

private partial def hasLink : Verso.Output.Html → Bool
  | .text .. | .raw .. => false
  | .seq children => children.any hasLink
  | .element tag _ content => tag == "a" || hasLink content

/-- Cast and native replay draw a token and its hover from the highlighted code
alone. Links from tokens to this site's documentation or examples need the
traversal state, so code that has any keeps the excerpt native. -/
private def requireUnlinkedCode (state : TraverseState)
    (code : SubVerso.Highlighting.Highlighted) : Except String Unit := do
  let context : Verso.Code.HighlightHtmlM.Context Genre.Manual :=
    { linkTargets := state.localTargets, traverseContext := {}, definitionIds := {}, options := {} }
  let (html, _) := ((code.inlineHtml (g := Genre.Manual) none).run context).run {}
  if hasLink html then throw "code that links into this site has no typed rendering"

/-- The page owns its index targets. Verso's index directives contribute
no visible content to an excerpt, including their arguments. -/
private def indexDirectives : Array Name :=
  #[``Verso.Genre.Manual.index, ``Verso.Genre.Manual.see]

/-- The two renderers require complete, nonempty rows. In particular Manual's
row loop cannot advance with zero columns. Rebuild the payload without either
page tag. Manual still needs the block's internal traversal ID for dispatch. -/
private def excerptTableData (data : Json) (blocks : Array PreviewSource.ManualBlock) :
    Except String Json := do
  let (columns, header, _, _, alignment) ← fromJson? (α :=
    Nat × Bool × Option String × Option Tag × Option TableConfig.Alignment) data
  let #[.ul cells] := blocks | throw "Expected a list of table cells"
  if columns == 0 || cells.isEmpty || cells.size % columns != 0 then
    throw "Expected complete, nonempty table rows"
  return (Verso.Genre.Manual.Block.table columns header none alignment).data

/-- A native-only sibling keeps the page's traversal state in scope. Manual
looks up the table ID in that state, independently of the payload's tags.
Strip only the table's own ID, preserving the markup of its cells. -/
private def excerptTable : BlockDescr :=
  let table := Verso.Genre.Manual.Block.table.descr
  { table with toHtml := table.toHtml.map fun render goI goB id data blocks => do
      match excerptTableData data blocks with
      | .error error =>
        Verso.reportError s!"Malformed preview table: {error}"
        return .empty
      | .ok payload =>
        let html ← render goI goB id payload blocks
        let .element tag attrs body := html | return html
        return .element tag (attrs.filter (·.1 != "id")) body }

/-- Suppress page targets when an excerpt needs native rendering. -/
def withExcerptRendering (impls : ExtensionImpls) : ExtensionImpls :=
  let impls := impls.insertBlock ``Verso.Genre.Manual.Block.table excerptTable
    |>.insertInline ``Verso.Genre.Manual.deftech {
      traverse := fun _ _ _ => pure none
      toTeX := none
      toHtml := some fun go _ _ content => return .seq (← content.mapM go)
    }
  indexDirectives.foldl (fun out name => out.insertInline name {
    traverse := fun _ _ _ => pure none
    toTeX := none
    toHtml := some fun _ _ _ _ => pure .empty
  }) impls

/-- The native rendering of a resolved reference, the HTML `Inline.informal` renders. -/
def resolvedReferenceDescr : InlineDescr where
  traverse _ _ _ := pure none
  toTeX := none
  toHtml := some fun goI _id data content => do
    let children ← content.mapM goI
    let some reference ← ExtensionDecode.report? (ResolvedReference.decode data)
      | pure (.seq children)
    return HoverRender.referenceHtml reference children

/-- Inline Lean whose whole presentation is its highlighted payload. -/
private def inlineCodeImpls : List (Name × InlineDescr) := [
  (``Verso.Genre.Manual.InlineLean.Inline.lean, Verso.Genre.Manual.InlineLean.Inline.lean.descr),
  (``Verso.Genre.Manual.InlineLean.Inline.name, Verso.Genre.Manual.InlineLean.Inline.name.descr),
  (``Verso.Genre.Manual.leanFromMarkdown, Verso.Genre.Manual.leanFromMarkdown.inlinedescr),
  (``Verso.Genre.Manual.tacticInline, Verso.Genre.Manual.tacticInline.descr)]

/-- Traversal already registered definitions. Replay only needs the highlighted tokens. -/
private def prepareInlineCode (state : TraverseState) (ext : Genre.Manual.Inline) :
    Except String Genre.Manual.Inline := do
  if ext.name == ``Verso.Genre.Manual.InlineLean.Inline.lean then
    let .arr #[code, _] := ext.data | throw "Malformed inline Lean"
    requireUnlinkedCode state (← fromJson? code)
    return { ext with data := .arr #[code, .arr #[]] }
  requireUnlinkedCode state (← fromJson? ext.data)
  return ext

/-- Prose and code panels replay the same Manual block. Retain the dispatch ID, but
never export the traversal definitions, source file, range or raw code child.
The external-module block has a different payload that Cast cannot yet decode. -/
private def prepareLeanBlock (ext : Genre.Manual.Block) (children : Array PreviewSource.ManualBlock)
    (check : SubVerso.Highlighting.Highlighted → Except String Unit) :
    Except String Genre.Manual.Block := do
  unless ext.name == ``Verso.Genre.Manual.InlineLean.Block.lean do
    throw "Unsupported Lean block"
  match children with
  | #[] | #[.code _] => pure ()
  | _ => throw "Lean block has rich children"
  let .arr #[code, _, _, _] := ext.data | throw "Malformed Lean block"
  check (← fromJson? code)
  return { ext with data := .arr #[code, .arr #[], .null, .null] }

/-- Code panels show standalone highlighted examples. Keep a rich panel native as a whole. -/
def prepareCodePanel? (blocks : Array PreviewSource.ManualBlock) :
    Option (Array PreviewSource.ManualBlock) := do
  guard (!blocks.isEmpty)
  blocks.mapM fun block => do
    let .other ext children := block | none
    let prepared ← (prepareLeanBlock ext children (fun _ => pure ())).toOption
    return .other prepared #[]

/-- Manual extensions that Cast can render and native consumers can replay
without the original traversal. The registry admits and renders the same set. -/
private def excerptImpls : ExtensionImpls :=
  .fromLists (inlineCodeImpls ++ [
    (resolvedReferenceExtension, resolvedReferenceDescr),
    (mathExtension, Informal.Math.Inline.bpMath.descr)]) [
    (``Verso.Genre.Manual.Block.paragraph, Verso.Genre.Manual.Block.paragraph.descr),
    (``Verso.Genre.Manual.Block.table, excerptTable),
    (``Verso.Genre.Manual.InlineLean.Block.lean, Verso.Genre.Manual.InlineLean.Block.lean.descr)]

/-- Lower references and citations with the native resolvers. Check every
child of a supported container so a nested extension that needs page state
keeps the entire excerpt on the native rendering path. -/
def prepare (state : TraverseState) (blocks : Array PreviewSource.ManualBlock) :
    Except String Prepared := do
  let pending ← blocks.mapM <| Verso.Doc.Block.rewriteOtherM (genre1 := Genre.Manual) (genre2 := Prepared.genre)
    (fun visit ext children => do
      if indexDirectives.contains ext.name then return .concat #[]
      let body ← children.mapM visit
      if ext.name == ``Informal.Inline.informal then
        let data : InlineData ← fromJson? ext.data
        let target ← RenderingResolution.referencePresentation state data.label
        let content := if body.isEmpty then #[.text target.title] else body
        return .other (.inr ⟨ext.id, target⟩) content
      if ext.name == ``Informal.Cite.Inline.bpCite then
        return cite state (← fromJson? ext.data) body
      if ext.name == ``Verso.Genre.Manual.Inline.ref then
        return ← sectionLink ext.data body
      if ext.name == ``Verso.Genre.Manual.tech then
        return ← termLink state ext.data body
      -- The page owns the term's anchor. Only a link target styles the term.
      if ext.name == ``Verso.Genre.Manual.deftech then return .concat body
      if inlineCodeImpls.any (·.1 == ext.name) then
        return .other (.inl (← prepareInlineCode state ext)) #[]
      unless (excerptImpls.getInline? ext.name).isSome do
        throw s!"inline extension `{ext.name}` has no typed rendering"
      return .other (.inl ext) body)
    (fun _ visit ext children => do
      unless (excerptImpls.getBlock? ext.name).isSome do
        throw s!"block extension `{ext.name}` has no typed rendering"
      if ext.name == ``Verso.Genre.Manual.InlineLean.Block.lean then
        return .other (← prepareLeanBlock ext children (requireUnlinkedCode state)) #[]
      let data ← if ext.name == ``Verso.Genre.Manual.Block.table then
          excerptTableData ext.data children
        else do
          unless ext.data == .null do throw "Expected a paragraph without data"
          pure .null
      return .other { ext with data } (← children.mapM visit))

  return ⟨pending⟩

/-- Selection is total and needs no traversal state. A reference never
inspects its target's body, even when two bodies refer to each other. -/
def Prepared.finish (prepared : Prepared) (available : PreviewKey → Bool) :
    Array PreviewSource.ManualBlock :=
  prepared.blocks.map <| Verso.Doc.Block.rewriteOther (genre1 := Prepared.genre) (genre2 := Genre.Manual)
    (fun visit inline children =>
      .other (inline.elim id (·.finish available)) (children.map visit))
    (fun _ visit ext children => .other ext (children.map visit))

/-- Page-only directives do not make an excerpt visible. Treat unknown
extensions as content, even with no children (e.g. an automatic title). -/
private def blankInline : Verso.Doc.Inline Genre.Manual → Bool
  | .text text => BrowserString.isBlank text
  | .linebreak .. => true
  | .concat xs | .emph xs | .bold xs => xs.attach.all fun ⟨x, _⟩ => blankInline x
  | .other ext _ => indexDirectives.contains ext.name
  | _ => false

private def blankBlock : PreviewSource.ManualBlock → Bool
  | .para xs => xs.all blankInline
  | .concat xs | .blockquote xs => xs.attach.all fun ⟨x, _⟩ => blankBlock x
  | .other ext xs =>
    ext.name == ``Verso.Genre.Manual.Block.paragraph && ext.data == .null &&
      xs.attach.all fun ⟨x, _⟩ => blankBlock x
  | _ => false

/-- Decide before choosing a renderer. Code and external markup are independent
sources of a preview, even if the authored prose contributes nothing. -/
def isBlank (blocks : Array PreviewSource.ManualBlock) : Bool :=
  blocks.all blankBlock

/-- Pack bodies into `previewBodyStore` and return this batch's locators. The batch
continues `previous` in fresh chunks, so reading prose never loads the code panels. -/
def pack (bodies : Array (String × Array PreviewSource.ManualBlock)) (perChunk : Nat := 32)
    (previous : Array VersoBlueprint.PackedChunk := #[]) :
    Array VersoBlueprint.PackedChunk × Std.HashMap String ChunkLocator :=
  VersoBlueprint.previewBodyStore.pack (fun records => encodeChunk { records }) bodies perChunk previous

/-! ## Native reading and rendering

Slides and grafts use the generated reader for the same Manual blocks that Cast
receives in the browser. Reading a saved site requires no traversal state. -/

/-- Load each addressed chunk once for both prose and highlighted inline panels,
from disk or from memory. Use the same generated decoder for both. -/
def loadBodies (locators : Array ChunkLocator) (load : String → IO String) :
    IO (Std.HashMap String (Array PreviewSource.ManualBlock)) :=
  VersoBlueprint.previewBodyStore.load (fun json => (readChunk json).map (·.records)) load locators

/-- Render a typed body as its native HTML, adding its code hovers to `hovers`.
`hasTexPrelude` says whether the site that generated it has a project TeX prelude,
as math needs to know. -/
def renderHtml (blocks : Array PreviewSource.ManualBlock) (hasTexPrelude : Bool)
    (hovers : Verso.Code.Hover.State Verso.Output.Html) : IO Informal.RenderedManualHtml := do
  let state := Informal.Math.withProjectPreludeFlag (TraverseState.initialize {}) hasTexPrelude
  Informal.renderManualBlocksHtmlWithStateAndHovers blocks excerptImpls state
    (logError := fun error => throw (IO.userError s!"Typed body: {error}")) (hoverState := hovers)

end Informal.PreviewBody
