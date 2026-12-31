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

deriving instance Lean.ToJson, Lean.FromJson for ResolvedReference

-- The shared name must be the extension's own.
#guard mathExtension == ``Informal.Math.Inline.bpMath

abbrev ManualBodyChunk := BodyChunk PreviewSource.ManualBlock

run_elab do
  let chunk := Lean.mkConst ``Informal.PreviewBody.ManualBodyChunk
  Vir.Interface.JsonSafeWriter.generate `Informal.PreviewBody.encodeChunk chunk
  Vir.Interface.JsonSafeReader.generate `Informal.PreviewBody.readChunk chunk

/-- A body checked independently of the order in which its targets occur. -/
abbrev Prepared := (PreviewKey → Bool) → Array PreviewSource.ManualBlock

private def reference (state : TraverseState) (ext : Genre.Manual.Inline) (label : Data.Label)
    (target : RenderingResolution.Reference) (available : PreviewKey → Bool) : Genre.Manual.Inline :=
  let trigger := match target.previewKeys.find? available with
    | some key => (target.previewTarget state label key).attrs
    | none => #[]
  let resolved : ResolvedReference := { label := label.toString (escape := false), href := target.href, trigger }
  { ext with name := resolvedReferenceExtension, data := toJson resolved }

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
      let .ok target := RenderingResolution.reference state data.label | return .concat content
      return .other (reference state ext data.label target available) content)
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
    let some (reference : ResolvedReference) ← ExtensionDecode.decode? data
        (fun error => s!"Malformed resolved reference ({error}): {data}")
      | pure .empty
    let link := HoverRender.referenceLink reference.label reference.href (.seq (← content.mapM goI))
    return .element "span" #[] (HoverRender.inlinePreviewTrigger reference.trigger link)

/-- Manual extensions that Cast can render and native consumers can replay
without the original traversal. The registry admits and renders the same set. -/
private def excerptImpls : ExtensionImpls :=
  .fromLists [
    (resolvedReferenceExtension, resolvedReferenceDescr),
    (mathExtension, Informal.Math.Inline.bpMath.descr)] [
    (``Verso.Genre.Manual.Block.paragraph, Verso.Genre.Manual.Block.paragraph.descr),
    (``Verso.Genre.Manual.Block.table, excerptTable)]

/-- Lower references and citations with the native resolvers. Check every
child of a supported container so a nested extension that needs page state
keeps the entire excerpt on the native rendering path. -/
def prepare (state : TraverseState) (blocks : Array PreviewSource.ManualBlock) :
    Except String Prepared := do
  -- Only inline extensions can depend on the site's eventual defaults.
  let pendingGenre : Verso.Doc.Genre := { Genre.Manual with
    Inline := (PreviewKey → Bool) → Genre.Manual.Inline }
  let pending ← blocks.mapM <| Verso.Doc.Block.rewriteOtherM (genre1 := Genre.Manual) (genre2 := pendingGenre)
    (fun visit ext children => do
      if indexDirectives.contains ext.name then return .concat #[]
      let body ← children.mapM visit
      if ext.name == ``Informal.Inline.informal then
        let data : InlineData ← fromJson? ext.data
        let target ← RenderingResolution.reference state data.label
        let content := if body.isEmpty then #[.text target.title] else body
        return .other (reference state ext data.label target) content
      if ext.name == ``Informal.Cite.Inline.bpCite then
        return cite state (← fromJson? ext.data) body
      if ext.name == ``Verso.Genre.Manual.Inline.ref then
        return ← sectionLink ext.data body
      unless (excerptImpls.getInline? ext.name).isSome do
        throw s!"inline extension `{ext.name}` has no typed rendering"
      return .other (fun _ => ext) body)
    (fun _ visit ext children => do
      unless (excerptImpls.getBlock? ext.name).isSome do
        throw s!"block extension `{ext.name}` has no typed rendering"
      let data ← if ext.name == ``Verso.Genre.Manual.Block.table then
          excerptTableData ext.data children
        else do
          unless ext.data == .null do throw "Expected a paragraph without data"
          pure .null
      return .other { ext with data } (← children.mapM visit))

  -- The structural map is total. It neither decodes extensions nor looks up
  -- authored references, citations or section destinations a second time.
  return fun available =>
    pending.map <| Verso.Doc.Block.rewriteOther (genre1 := pendingGenre) (genre2 := Genre.Manual)
      (fun visit make children => .other (make available) (children.map visit))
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
continues `previous` in fresh chunks, so prose never loads highlighted code. -/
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

/-- Render a typed body as its native HTML. `hasTexPrelude` says whether the site that
generated it has a project TeX prelude, as math needs to know. -/
def renderHtml (blocks : Array PreviewSource.ManualBlock) (hasTexPrelude : Bool) :
    IO Verso.Output.Html := do
  let state := Informal.Math.withProjectPreludeFlag (TraverseState.initialize {}) hasTexPrelude
  Informal.renderManualBlocksHtmlWithState blocks excerptImpls state
    (logError := fun error => throw (IO.userError s!"Typed body: {error}"))

end Informal.PreviewBody
