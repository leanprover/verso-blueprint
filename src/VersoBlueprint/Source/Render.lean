/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.Source
public import VersoBlueprint.TraversalIndex

public section

open Verso.Genre Manual

namespace Informal.Source

@[block_extension Block.sourceDocument]
public def Block.sourceDocument.descr : BlockDescr where
  traverse _id data _contents := do
    let some document ← Informal.ExtensionDecode.decode? (α := Document) data
        (fun err => s!"Malformed source document data ({err}): {data}")
      | return none
    match Informal.TraversalIndex.SourceDocuments.data? (← get) document.id with
    | some existing =>
        unless existing == document do
          Verso.reportError s!"Source document '{document.id}' was declared more than once with conflicting metadata"
    | none =>
        modify fun st => Informal.TraversalIndex.SourceDocuments.saveData st document.id document
    return none
  toTeX := some <| fun _ _ _ _ _ => pure .empty
  toHtml :=
    open Verso.Doc.Html in
    some <| fun _ _ _ _ _ => pure .empty

end Informal.Source
