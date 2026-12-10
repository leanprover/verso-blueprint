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
meta import Vir.Compiler.Interface.LibraryAdapters

public section
namespace VersoBlueprintVirClientTests.DeclSnippet

open SubVerso.Highlighting
open VersoBlueprint.DeclSnippet

abbrev DenseSubVersoExport :=
  DenseExport Token Export.MessageContents Export.Goal Export.Highlighted

abbrev ManualDeclChunk :=
  DeclChunk DenseSubVersoExport (Verso.Doc.Block Verso.Genre.Manual)

/-- Checked codec adapter for `Verso.Genre.Manual.Block.properties : Verso.NameMap String`. -/
def manualPropertiesFromEntries (entries : Array (Lean.Name × String)) :
    Except String (Verso.NameMap String) := do
  let mut map : Verso.NameMap String := {}
  for (key, value) in entries do
    if h : Verso.NameMap.isPublic key then
      map := map.insert key value h
    else
      throw "Manual properties require a nonempty all-string Name chain"
  return map

/-- Serialize `Verso.NameMap String` entries preserving `Lean.Name` components. -/
def manualPropertiesToEntries (map : Verso.NameMap String) : Array (Lean.Name × String) := Id.run do
  let mut entries := #[]
  for (key, value) in map do
    entries := entries.push (key.toName, value)
  return entries

run_meta do
  let .forallE _ wire outcome _ := (← Lean.getConstInfo ``manualPropertiesFromEntries).type
    | Lean.throwError "unexpected property decoder type"
  let #[_, source] := outcome.getAppArgs
    | Lean.throwError "unexpected property decoder result"
  Vir.Interface.registerClosedLibraryAdapter source wire
    ``manualPropertiesFromEntries ``manualPropertiesToEntries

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
