module

public import VersoManual
public import VersoBlueprint.PreviewManifest
public import ProjectTemplate.Blueprint

public section

open Verso Doc
open Verso.Genre Manual

namespace ProjectTemplate

def site (capture : Informal.BlueprintCapture) (args : List String) : IO UInt32 :=
  Informal.PreviewManifest.blueprintMainWithPreviewData
    capture
    (%doc ProjectTemplate.Blueprint)
    args
    (extensionImpls := by exact extension_impls%)

end ProjectTemplate
