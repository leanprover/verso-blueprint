/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import VersoBlueprint.Realizations.Completion

namespace Verso.VersoBlueprintTests

open Lean Informal.Frontier

-- Only tests construct synthetic saved sites without assessing a project.
-- Exercise the same decoding boundary as a site read.
deriving instance ToJson for Informal.Frontier.Layout.Work

def fixtureSnapshot (work : Work) (base : Snapshot := default) : Snapshot :=
  match fromJson? ((toJson base).mergeObj (toJson work)) with
  | .ok snapshot => snapshot
  | .error err => panic! err

/-- A persisted frontier use, optionally reported as a missing node by capture. -/
def fixtureUseEdge (srcNode srcRole dstNode : Name) (defaultVisible : Bool := true)
    (missingNode : Bool := false) : Informal.Frontier.UseEdge := {
  source := { node := srcNode, origin := `verso, format := `prose, role := srcRole }
  authoredSelector := .bare dstNode
  selectedTargets := #[]
  edgePurpose := .validation
  resolutionOutcome := {
    diagnostic := if missingNode then some {
      code := Informal.Realizations.DiagnosticCode.missingNode
      subject := dstNode.toString, message := "Endpoint node does not exist" } else none }
  origin := .manual
  intent := .regular
  defaultVisible
}

end Verso.VersoBlueprintTests
