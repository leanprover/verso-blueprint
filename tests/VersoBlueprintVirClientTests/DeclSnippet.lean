/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
module

public import SubVerso.Highlighting.Export
public import VersoManual.Basic
public import VersoBlueprintRuntime.DeclSnippet
public meta import Vir.Attributes
public import VersoCast.Manual.Codec

public section
namespace VersoBlueprintVirClientTests.DeclSnippet

open SubVerso.Highlighting
open VersoBlueprint.DeclSnippet

abbrev DenseSubVersoExport :=
  DenseExport Token Export.MessageContents Export.Goal Export.Highlighted

abbrev ManualDeclChunk :=
  DeclChunk DenseSubVersoExport (Verso.Doc.Block Verso.Genre.Manual)

private def declKindTag : DeclKind → String
  | .«theorem» => "theorem"
  | .«def» => "def"
  | .«abbrev» => "abbrev"
  | .«opaque» => "opaque"
  | .«axiom» => "axiom"
  | .«structure» => "structure"
  | .«class» => "class"
  | .«inductive» => "inductive"
  | .ctor => "ctor"
  | .recursor => "recursor"
  | .primitive => "primitive"

/-- Typed VIR entry point observing a `json-safe-v1` decoded `ManualDeclChunk`. -/
@[vir_export]
def observeDeclChunk (chunk : ManualDeclChunk) : Array String := Id.run do
  let mut out : Array String := #[
    s!"tokens={chunk.exports.tokens.size}",
    s!"code={chunk.exports.code.size}",
    s!"records={chunk.records.size}"
  ]
  for (key, snip) in chunk.records do
    let docBlocks := (snip.docstring?.map (·.size)).getD 0
    let orig := (snip.originalKind?.map declKindTag).getD "-"
    out := out.push
      s!"{key}|kind={declKindTag snip.declKind}|orig={orig}|hidden={snip.bodyHidden}|narrow={snip.signatureNarrow?.isSome}|docs={docBlocks}|sections={snip.sections.size}"
  return out

end VersoBlueprintVirClientTests.DeclSnippet
