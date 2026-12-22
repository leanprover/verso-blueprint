/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
-/
module

public import VersoBlueprintRuntime.CodeGroup
public import Lean.Data.Json.FromToJson
public import Std.Data.HashSet

public section

namespace Informal.PreviewManifest

deriving instance Lean.ToJson, Lean.FromJson for EntryKind

/-- Check canonical defaults during generation and native reads. Authored
aliases can coincide, but a canonical node has at most one default. -/
def recordDefault (seen : Std.HashSet String) (label : String) (kind : Option EntryKind) :
    Except String (Std.HashSet String) := do
  unless !label.isEmpty && kind.any (·.isBlueprintNodeTarget) do
    throw "Blueprint manifest default preview must identify a node"
  if seen.contains label then
    throw s!"Blueprint manifest contains duplicate default preview for {label}"
  return seen.insert label

end Informal.PreviewManifest
