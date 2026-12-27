/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/
import IsabelleBlueprint.Document
import VersoBlueprint.Rosetta.Analysis

open Lean Informal Informal.RosettaReplay Informal.RosettaAnalysis

def main (args : List String) : IO UInt32 := do
  match args with
  | ["plan", output] =>
    let text := IsabelleBlueprint.documentPart
    let resolve ← IO.ofExcept (← resolveSourceForPart text
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")]))
    let reqs ← IO.ofExcept (collectRosettaRequests resolve text)
    let excerpts ← IO.ofExcept (collectRosettaExcerpts text)
    IO.FS.writeFile output (Json.mkObj [("requests", toJson reqs), ("excerpts", toJson excerpts)]).pretty
    return 0
  | "analyze" :: output :: rest =>
    let cfg : Rosetta.ProverProfiles.IsabelleSessionConfig := match rest with
      | [exe] => { executable? := some exe }
      | [exe, root] => { executable? := some exe, root? := some root }
      | [] => {}
      | _ => {}
    if rest.length > 2 then
      throw <| IO.userError "usage: isabelle-blueprint-docs analyze BUNDLE [ISABELLE_EXE [ROOT]]"
    let bundle ← IO.ofExcept (← analyzeIsabelleBlueprint IsabelleBlueprint.documentPart cfg)
    IO.ofExcept (← saveRosettaBundle output bundle)
    IO.println s!"Analyzed {bundle.requests.size} Isabelle requests and {bundle.excerpts.size} excerpts in {bundle.contexts.size} contexts"
    return 0
  | _ =>
    throw <| IO.userError
      "usage: isabelle-blueprint-docs plan FILE | analyze BUNDLE [ISABELLE_EXE [ROOT]]"
