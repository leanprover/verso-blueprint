/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Cite
import VersoBlueprint.DeclSnippet
import VersoBlueprint.Informal.Reference
import VersoBlueprint.Informal.Uses
import VersoBlueprint.Math
import VersoBlueprint.PreviewRender
import VersoBlueprint.RenderingResolution
import VersoBlueprintRuntime.PreviewBody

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

-- The runtime type is `Init`-only, so each side derives its own codec.
deriving instance ToJson, FromJson for ResolvedReference

-- The shared name must be the extension's own.
#guard mathExtension == ``Informal.Math.Inline.bpMath

abbrev ManualBodyChunk := BodyChunk PreviewSource.ManualBlock

run_elab do
  Vir.Interface.JsonSafeWriter.generate `Informal.PreviewBody.encodeChunk
    (Lean.mkConst ``Informal.PreviewBody.ManualBodyChunk)

/-- Resolve an authored reference as `informalReferenceToHtml` does: the checked
reference, and the trigger of its first candidate preview that `available` admits.
Returns the title for references written without text. -/
def reference (state : TraverseState) (available : PreviewKey → Bool) (label : Data.Label) :
    Except String (ResolvedReference × String) := do
  let target ← RenderingResolution.reference state label
  let trigger := match target.previewKeys.find? available with
    | some key => (target.previewTarget state label key).attrs
    | none => #[]
  return ({ label := label.toString (escape := false), href := target.href, trigger }, target.title)

/-- A citation as Manual inlines with ordinary bibliography links, in the shared layout. -/
def cite (state : TraverseState) (cfg : Cite.CiteInlineData)
    (note : Array (Verso.Doc.Inline Genre.Manual)) : Verso.Doc.Inline Genre.Manual :=
  let links := cfg.citations.map fun item =>
    let (text, href?) := item.reference state cfg.style
    match href? with
    | some href => #[Verso.Doc.Inline.link #[.text text] href]
    | none => #[.text text]
  .concat <| cfg.layout (fun text => #[.text text]) id links
    (if note.isEmpty then none else some note)

/-- A Verso section reference that traversal resolved within this site, as the plain
link Verso's own HTML renders. -/
def sectionLink (data : Json) (content : Array (Verso.Doc.Inline Genre.Manual)) :
    Except String (Verso.Doc.Inline Genre.Manual) := do
  unless (data.getObjVal? "remote").toOption.all (· == .null) do
    throw "a reference to another Verso site has no typed rendering"
  let destination ← data.getObjValAs? Verso.Multi.Link "resolvedDestination"
  return .link content destination.link

/-- The typed body of preview prose. Authored references, citations and resolved Verso
section references are lowered with the native resolvers, and the other extensions in
`typedInlineExtensions` are kept. Any other extension, or a reference that does not
resolve, is an error naming it: that prose keeps its rendered fragment. -/
def resolveBlocks (state : TraverseState) (available : PreviewKey → Bool)
    (blocks : Array PreviewSource.ManualBlock) : Except String (Array PreviewSource.ManualBlock) :=
  blocks.mapM <| Verso.Doc.Block.rewriteOtherM (genre1 := Genre.Manual) (genre2 := Genre.Manual)
    (fun visit ext children => do
      let body ← children.mapM visit
      if ext.name == ``Informal.Inline.informal then
        let data : InlineData ← fromJson? ext.data
        let (target, title) ← reference state available data.label
        let content := if body.isEmpty then #[.text title] else body
        return .other { ext with name := resolvedReferenceExtension, data := toJson target } content
      if ext.name == ``Informal.Cite.Inline.bpCite then
        return cite state (← fromJson? ext.data) body
      if ext.name == ``Verso.Genre.Manual.Inline.ref then
        return ← sectionLink ext.data body
      unless typedInlineExtensions.contains ext.name do
        throw s!"inline extension `{ext.name}` has no typed rendering"
      return .other ext body)
    (fun _ _ ext _ => throw s!"block extension `{ext.name}` has no typed rendering")

/-- Whether this prose has a typed body. Nested preview selection does not affect it. -/
def isTyped (state : TraverseState) (blocks : Array PreviewSource.ManualBlock) : Bool :=
  (resolveBlocks state (fun _ => false) blocks).isOk

/-- Whether typed prose renders nothing. Every other typed block renders an element,
which preview bodies count as content. -/
partial def isBlank (blocks : Array PreviewSource.ManualBlock) : Bool :=
  blocks.all fun
    | .concat children => isBlank children
    | _ => false

/-- An encoded body chunk ready to write to `previewBodyStore.directory`. -/
structure PackedChunk where
  chunkName : String
  revision : String
  json : String
deriving Repr

/-- Pack bodies into bounded, content-hashed chunks and return each key's locator. -/
def pack (bodies : Array (String × Array PreviewSource.ManualBlock)) (perChunk : Nat := 32) :
    Array PackedChunk × Std.HashMap String ChunkLocator := Id.run do
  let sorted := bodies.qsort (·.1 < ·.1)
  let limit := max 1 perChunk
  let mut chunks := #[]
  let mut locators := {}
  let mut start := 0
  while start < sorted.size do
    let records := sorted.extract start (start + limit)
    let json := encodeChunk { records }
    let revision := VersoBlueprint.DeclSnippet.contentRevisionHex json
    let chunkName := s!"bodies-{chunks.size}-{revision}.json"
    chunks := chunks.push { chunkName, revision, json }
    for (key, _) in records do
      locators := locators.insert key { chunkName, revision, recordKey := key }
    start := start + limit
  return (chunks, locators)

/-! ## Native reading and rendering

Slides render Blueprint nodes at build time from a site's generated data, without its
traversal state. They read typed bodies with this decoder, which mirrors the
`json-safe-v1` encoding `encodeChunk` writes, and render them with the native
renderers of exactly the extensions a typed body may contain. -/

namespace Read

private def kind (json : Json) : Except String String := json.getObjValAs? String "kind"
private def value (json : Json) : Except String Json := json.getObjVal? "value"
private def field (json : Json) (name : String) : Except String Json := do
  (← json.getObjVal? "fields").getObjVal? name

private def array (read : Json → Except String α) : Json → Except String (Array α)
  | .arr items => items.mapM read
  | json => throw s!"expected an array, got {json.compress}"

private def nat (json : Json) : Except String Nat := do
  let text ← json.getStr?
  match text.toNat? with
  | some n => pure n
  | none => throw s!"expected a natural number, got {text}"

private def int (json : Json) : Except String Int := do
  let text ← json.getStr?
  match text.toInt? with
  | some n => pure n
  | none => throw s!"expected an integer, got {text}"

private partial def name (json : Json) : Except String Name := do
  match ← kind json with
  | "anonymous" => pure .anonymous
  | "str" => return .str (← name (← field json "pre")) (← (← field json "str").getStr?)
  | "num" => return .num (← name (← field json "pre")) (← nat (← field json "i"))
  | other => throw s!"unknown name constructor {other}"

private def option (read : Json → Except String α) (json : Json) : Except String (Option α) := do
  match ← kind json with
  | "none" => pure none
  | "some" => some <$> read (← value json)
  | other => throw s!"unknown option constructor {other}"

private def internalId (json : Json) : Except String Verso.Multi.InternalId := do
  fromJson? (Json.num (← nat (← json.getObjVal? "id")))

private def mathMode (json : Json) : Except String Lean.Doc.MathMode := do
  match ← kind json with
  | "inline" => pure .inline
  | "display" => pure .display
  | other => throw s!"unknown math mode {other}"

private def manualInline (json : Json) : Except String Verso.Genre.Manual.Inline := do
  return { name := ← name (← json.getObjVal? "name"), id := ← option internalId (← json.getObjVal? "id"),
           data := ← json.getObjVal? "data" }

partial def inline (json : Json) : Except String (Verso.Doc.Inline Genre.Manual) := do
  let inlines := fun json => array inline json
  match ← kind json with
  | "text" => return .text (← (← value json).getStr?)
  | "emph" => return .emph (← inlines (← value json))
  | "bold" => return .bold (← inlines (← value json))
  | "code" => return .code (← (← value json).getStr?)
  | "math" => return .math (← mathMode (← field json "mode")) (← (← field json "string").getStr?)
  | "linebreak" => return .linebreak (← (← value json).getStr?)
  | "link" => return .link (← inlines (← field json "content")) (← (← field json "url").getStr?)
  | "footnote" => return .footnote (← (← field json "name").getStr?) (← inlines (← field json "content"))
  | "image" => return .image (← (← field json "alt").getStr?) (← (← field json "url").getStr?)
  | "concat" => return .concat (← inlines (← value json))
  | "other" => return .other (← manualInline (← field json "container")) (← inlines (← field json "content"))
  | other => throw s!"unknown inline constructor {other}"

partial def block (json : Json) : Except String (Verso.Doc.Block Genre.Manual) := do
  let blocks := fun json => array block json
  let listItem := fun (json : Json) => do
    return ({ contents := ← blocks (← json.getObjVal? "contents") } : Lean.Doc.ListItem _)
  let descItem := fun (json : Json) => do
    return ({ term := ← array inline (← json.getObjVal? "term"),
              desc := ← blocks (← json.getObjVal? "desc") } : Lean.Doc.DescItem _ _)
  match ← kind json with
  | "para" => return .para (← array inline (← value json))
  | "code" => return .code (← (← value json).getStr?)
  | "ul" => return .ul (← array listItem (← value json))
  | "ol" => return .ol (← int (← field json "start")) (← array listItem (← field json "items"))
  | "dl" => return .dl (← array descItem (← value json))
  | "blockquote" => return .blockquote (← blocks (← value json))
  | "concat" => return .concat (← blocks (← value json))
  | other => throw s!"a typed body has no {other} block"

end Read

/-- Read a body chunk written by `encodeChunk`. -/
def readChunk (json : Json) : Except String (BodyChunk PreviewSource.ManualBlock) := do
  let records ← Read.array (fun record => do
      return (← record.getObjValAs? String "fst", ← Read.array Read.block (← record.getObjVal? "snd")))
    (← json.getObjVal? "records")
  return { records }

/-- Typed bodies by record key, from the chunk files of a generated data directory. -/
def readBodies (dataDir : System.FilePath) (locators : Array ChunkLocator) :
    IO (Std.HashMap String (Array PreviewSource.ManualBlock)) := do
  let mut bodies := {}
  let mut read : Std.HashSet String := {}
  for loc in locators do
    if read.contains loc.chunkName then continue
    read := read.insert loc.chunkName
    let path := dataDir / VersoBlueprint.previewBodyStore.directory / loc.chunkName
    let json ← IO.ofExcept <| Json.parse (← IO.FS.readFile path)
    let chunk ← IO.ofExcept <| (readChunk json).mapError (s!"Blueprint body chunk {path}: " ++ ·)
    for (key, blocks) in chunk.records do
      bodies := bodies.insert key blocks
  return bodies

/-- The native rendering of a resolved reference, as `Inline.informal` renders it. -/
def resolvedReferenceDescr : InlineDescr where
  traverse _ _ _ := pure none
  toTeX := none
  toHtml := some fun goI _id data content => do
    let some (reference : ResolvedReference) ← ExtensionDecode.decode? data
        (fun error => s!"Malformed resolved reference ({error}): {data}")
      | pure .empty
    let content ← content.mapM goI
    let label := reference.label
    let node : Verso.Output.Html := match reference.href with
      | some href => .element "a" #[("href", href), ("title", label)] (.seq content)
      | none => .element "span" #[("title", label)] (.seq content)
    let node := if reference.trigger.isEmpty then node else .element "span" reference.trigger node
    return .element "span" #[] node

/-- Render a typed body as its native HTML. `hasTexPrelude` says whether the site that
generated it has a project TeX prelude, as math needs to know. -/
def renderHtml (blocks : Array PreviewSource.ManualBlock) (hasTexPrelude : Bool) :
    IO Verso.Output.Html := do
  let impls := ({} : ExtensionImpls)
    |>.insertInline resolvedReferenceExtension resolvedReferenceDescr
    |>.insertInline mathExtension Informal.Math.Inline.bpMath.descr
  let state := Informal.Math.withProjectPreludeFlag (TraverseState.initialize {}) hasTexPrelude
  Informal.renderManualBlocksHtmlWithState blocks impls state
    (logError := fun error => throw (IO.userError s!"Typed body: {error}"))

end Informal.PreviewBody
