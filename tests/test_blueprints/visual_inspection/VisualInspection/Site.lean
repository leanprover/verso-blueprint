import VersoManual
import VersoBlueprint.PreviewManifest
import VisualInspection.Blueprint

open Verso Doc
open Verso.Genre Manual

def VisualInspection.site : Informal.SiteBuild := fun capture args =>
  Informal.PreviewManifest.blueprintMainWithPreviewData
    capture
    (%doc VisualInspection.Blueprint)
    args
