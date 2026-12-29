/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import VersoManual
public import VersoBlueprint.Informal.Group
public import VersoBlueprint.Lib.ExtensionDecode
public import VersoBlueprint.TraversalIndex

public section

open Lean
open Verso.Genre Manual

namespace Informal

@[block_extension Block.groupMetadata]
public def Block.groupMetadata.descr : BlockDescr where
  traverse _id data _contents := do
    let some groupData ← ExtensionDecode.decode? (α := GroupBlockData) data
        (fun _ => "Malformed data in Block.groupMetadata.traverse")
      | return none
    modify fun st =>
      Informal.TraversalIndex.Groups.saveData st groupData.label (toJson groupData)
    return none
  toTeX := some <| fun _ _ _ _ _ => pure .empty
  toHtml :=
    open Verso.Doc.Html in
    open Verso.Output.Html in
    some <| fun _ _ _ data _ => do
      let some _ ← ExtensionDecode.decode? (α := GroupBlockData) data
          (fun _ => "Malformed data in Block.groupMetadata.toHtml")
        | pure .empty
      pure .empty

end Informal
