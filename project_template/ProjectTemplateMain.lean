-- Keep the generator entry point non-module so `blueprint_render_model%`
-- receives transitive `.olean.private` and `.olean.server` artifacts for
-- proof/sorry verification, semantic fingerprints, declaration ranges, and
-- compiled docstrings while all library/chapter modules under
-- `ProjectTemplate/` use Lean's `module` system.
import VersoManual
import VersoBlueprint.PreviewManifest
import ProjectTemplate.Blueprint

open Verso Doc
open Verso.Genre Manual

def main (args : List String) : IO UInt32 :=
  Informal.PreviewManifest.blueprintMainWithPreviewData
    (%doc ProjectTemplate.Blueprint)
    args
    (extensionImpls := by exact extension_impls%)
