/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoBlueprint.PreviewManifest.RelatedPanel
import Vir.Package.JsonSafeReader
import Vir.Compiler.Interface.JsonSafeReader

namespace Verso.VersoBlueprintTests.Blueprint.Support

open Informal.RelatedPanel (Badge Row)

abbrev RelationTable := Array Row

run_elab do
  Vir.Interface.JsonSafeReader.generate
    `Verso.VersoBlueprintTests.Blueprint.Support.readRelationTable (Lean.mkConst ``RelationTable)

/-- Read actual scripts, including nested blocks, with the same row type as the browser. -/
def relationRows (html : String) : Except String RelationTable := do
  let mut result := #[]
  for part in (html.splitOn "class=\"bp-relation-entries\">").drop 1 do
    let rows ← Lean.Json.parse (part.splitOn "</script>").head! >>= readRelationTable
    result := result ++ rows
  return result

def hasRelationBadge (html : String) (badge : Badge) : Bool :=
  (relationRows html).toOption.any fun rows => rows.any fun row => row.badges.contains badge

def hasRelationTarget (html : String) (target : Informal.PreviewManifest.RelatedEntry) : Bool :=
  (relationRows html).toOption.any fun rows => rows.any fun row =>
    row.title == target.title && row.label == Informal.Data.Label.publicString target.label &&
    row.href == target.href && row.previewKey == target.previewKey.map (·.value)

end Verso.VersoBlueprintTests.Blueprint.Support
