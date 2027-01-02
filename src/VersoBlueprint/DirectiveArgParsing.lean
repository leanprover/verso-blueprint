/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public section

namespace Informal.DirectiveArgParsing

/--
Split a comma-separated directive argument into trimmed, non-empty pieces.

Verso directive arguments do not currently have a list-valued syntax, so several
Blueprint options accept compact comma-separated strings.
-/
def splitCommaSeparatedList (s : String) : Array String :=
  s.splitOn ","
  |>.toArray
  |>.map (·.trimAscii.toString)
  |>.filter (fun p => !p.isEmpty)

/-- Canonical tag normalization shared by `:::tag`, node directives, live prose
filters, and CLI queries. -/
def normalizeTag (raw : String) : String :=
  raw.trimAscii.toString.toLower

/-- Split a comma-separated tag list into unique normalized tags in source order. -/
def normalizeTagList (raw : String) : Array String :=
  splitCommaSeparatedList raw
  |>.map normalizeTag
  |>.foldl (init := #[]) fun acc tag => if acc.contains tag then acc else acc.push tag

end Informal.DirectiveArgParsing
