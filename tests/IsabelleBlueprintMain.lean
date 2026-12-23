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
    let doc := IsabelleBlueprint.document
    let resolve ← IO.ofExcept (← resolveSourceForPart doc.text
      (srcDirs? := some #["tests"]) (packageSrcDirs? := some #[("VersoBlueprint", "tests")])
      (model? := some doc.model))
    let reqs ← IO.ofExcept (collectRosettaRequests resolve doc.text (model? := some doc.model))
    let excerpts ← IO.ofExcept (collectRosettaExcerpts doc.text (model? := some doc.model))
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
    let doc := IsabelleBlueprint.document
    let bundle ← IO.ofExcept (← analyzeIsabelleBlueprint doc.text cfg (model? := some doc.model))
    IO.ofExcept (← saveRosettaBundle output bundle)
    IO.println s!"Analyzed {bundle.requests.size} Isabelle requests and {bundle.excerpts.size} excerpts in {bundle.contexts.size} contexts"
    return 0
  | ["render", bundle, output] =>
    let doc := IsabelleBlueprint.document
    Informal.PreviewManifest.blueprintMainWithPreviewData doc.text
      ["--output", output, "--with-html-single", "--with-html-multi", "--with-tex",
       "--rosetta-bundle", bundle]
      (extensionImpls := by exact extension_impls%)
      (model? := some doc.model)
      (rosettaSourceDirs := #["tests"])
      (rosettaPackageSrcDirs := #[("VersoBlueprint", "tests")])
  | ["baseline", output] =>
    let doc := IsabelleBlueprint.document
    Informal.PreviewManifest.blueprintMainWithPreviewData doc.text
      ["--output", output, "--with-html-single", "--with-html-multi", "--with-tex"]
      (extensionImpls := by exact extension_impls%)
      (model? := some doc.model)
  | _ =>
    throw <| IO.userError
      "usage: isabelle-blueprint-docs plan FILE | analyze BUNDLE [ISABELLE_EXE [ROOT]] | render BUNDLE OUTPUT | baseline OUTPUT"
