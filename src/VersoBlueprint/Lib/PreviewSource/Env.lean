/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean
public import Verso
public import VersoManual
public import VersoBlueprint.Data
public import VersoBlueprint.Docstring.Manual
public import VersoBlueprint.Environment
public import VersoBlueprint.PreviewCache
public import VersoBlueprint.Lib.PreviewKey
public import VersoBlueprint.Realizations.Elaboration

public section

namespace Informal.PreviewSource

open Lean
open Informal Data Environment

abbrev ManualBlock := Verso.Doc.Block Verso.Genre.Manual

/-- A renderable facet from captured or elaborated sources. -/
structure Selection where
  facet : PreviewCache.Facet
  key : String
  blocks : Array ManualBlock
  unverifiedDocstring : Bool := false
deriving Inhabited, Repr

def Selection.ofBlocks (label : Name) (facet : PreviewCache.Facet) (blocks : Array ManualBlock) :
    Selection :=
  { facet, key := PreviewCache.key label facet, blocks }

def externalMarkupKey (label : Name) : String :=
  PreviewKey.externalMarkup label

private def selection? (env : Environment) (label : Name) (facet? : Option PreviewCache.Facet)
    (resolveDocstring : SourceData.SourceSelection → Option (Array ManualBlock))
    (unverified : Bool := false) : Option Selection := do
  let node ← (informalExt.getState env).inventory.get? label
  let (facet, (blocks, docstring)) ← PreviewCache.Facet.select? fun facet => do
    guard (facet?.all (· == facet))
    -- Resolve ambiguity before considering a docstring. A missing default
    -- can mean competing editions, even when a direct docstring exists.
    let source ← node.defaultCuratedSource? (match facet with
      | .statement => `statement
      | .proof => `proof)
    let (blocks, docstring) ← match source.payload with
      | .prose body => some (body.blocks, false)
      | .ownDocstring _ | .attachedDocstring _ => (·, true) <$> resolveDocstring source
      | _ => none
    guard (!blocks.isEmpty)
    return (blocks, docstring)
  return { Selection.ofBlocks label facet blocks with unverifiedDocstring := docstring && unverified }

/-- Failed capture permits a display-only preview of an attributed own docstring.
An explicit facet never falls back to another facet. -/
def environmentSelection? (env : Environment) (label : Name)
    (facet? : Option PreviewCache.Facet := none) : Option Selection :=
  selection? env label facet? (unverified := true) fun source => do
    let owner ← source.ownDocstring
    let doc ← (Docstring.directCompiled env owner.canonical).toOption
    guard (Docstring.isNonEmpty doc && Realizations.docstringFormat (Docstring.format doc) == source.format)
    return Docstring.manualBlocks doc

/-- Select a verified preview for one facet, or prefer statement then proof
when no facet is requested. -/
def capturedSelection? (env : Environment) (label : Name)
    (snapshot : Realizations.Assessment.Snapshot) (facet? : Option PreviewCache.Facet := none) :
    Option Selection :=
  selection? env label facet? fun source =>
    (snapshot.verifiedDocstringBlocks? source.selectedDocumentKey).map (·.blocks)

end Informal.PreviewSource
