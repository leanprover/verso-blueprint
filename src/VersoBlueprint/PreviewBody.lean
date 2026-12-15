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

deriving instance ToJson, FromJson for ResolvedReference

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

/-- Resolve the references and citations of preview blocks. Every other extension
is kept for the Cast renderer. Like native HTML, a reference or citation that does not
resolve renders as nothing; native rendering of the same blocks already reported it. -/
def resolveBlocks (state : TraverseState) (available : PreviewKey → Bool)
    (blocks : Array PreviewSource.ManualBlock) : Array PreviewSource.ManualBlock :=
  let nothing : Verso.Doc.Inline Genre.Manual := .concat #[]
  Id.run <| blocks.mapM <| Verso.Doc.Block.rewriteOtherM (genre1 := Genre.Manual) (genre2 := Genre.Manual)
    (fun visit ext children => do
      let body ← children.mapM visit
      if ext.name == ``Informal.Inline.informal then
        let .ok (data : InlineData) := fromJson? ext.data | return nothing
        let .ok (target, title) := reference state available data.label | return nothing
        let content := if body.isEmpty then #[.text title] else body
        return .other { ext with name := resolvedReferenceExtension, data := toJson target } content
      if ext.name == ``Informal.Cite.Inline.bpCite then
        let .ok cfg := fromJson? ext.data | return nothing
        return cite state cfg body
      return .other ext body)
    (fun _ visit ext children => do return .other ext (← children.mapM visit))

/-- An encoded body chunk ready to write to `previewBodyStore`. -/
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
