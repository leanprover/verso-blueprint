/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.Cite
import VersoBlueprint.DeclSnippet
import VersoBlueprint.Informal.Reference
import VersoBlueprint.Informal.Uses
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

deriving instance ToJson for ResolvedReference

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
link Verso's own HTML renders. Remote references keep their rendered fragment. -/
def sectionLink? (data : Json) (content : Array (Verso.Doc.Inline Genre.Manual)) :
    Option (Verso.Doc.Inline Genre.Manual) := do
  guard <| (data.getObjVal? "remote").toOption.all (· == .null)
  let destination ← (data.getObjValAs? Verso.Multi.Link "resolvedDestination").toOption
  return .link content destination.link

/-- The typed body of preview blocks, when the browser can render it faithfully.
Authored references, citations and resolved Verso section references are lowered with
the native resolvers. Any other extension in `typedInlineExtensions` is kept. Anything
else, including every block extension and a reference that does not resolve, leaves the
body on its rendered fragment: `none`. -/
def resolveBlocks (state : TraverseState) (available : PreviewKey → Bool)
    (blocks : Array PreviewSource.ManualBlock) : Option (Array PreviewSource.ManualBlock) :=
  blocks.mapM <| Verso.Doc.Block.rewriteOtherM (genre1 := Genre.Manual) (genre2 := Genre.Manual)
    (fun visit ext children => do
      let body ← children.mapM visit
      if ext.name == ``Informal.Inline.informal then
        let data : InlineData ← (fromJson? ext.data).toOption
        let (target, title) ← (reference state available data.label).toOption
        let content := if body.isEmpty then #[.text title] else body
        return .other { ext with name := resolvedReferenceExtension, data := toJson target } content
      if ext.name == ``Informal.Cite.Inline.bpCite then
        return cite state (← (fromJson? ext.data).toOption) body
      if ext.name == ``Verso.Genre.Manual.Inline.ref then
        return ← sectionLink? ext.data body
      guard (typedInlineExtensions.contains ext.name)
      return .other ext body)
    (fun _ _ _ _ => none)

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

end Informal.PreviewBody
