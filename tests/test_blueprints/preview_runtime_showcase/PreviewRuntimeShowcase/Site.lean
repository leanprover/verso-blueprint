import VersoManual
import VersoBlueprint.PreviewManifest
import PreviewRuntimeShowcase.Blueprint

open Verso Doc
open Verso.Genre Manual

def PreviewRuntimeShowcase.site : Informal.SiteBuild := fun capture args =>
  Informal.PreviewManifest.blueprintMainWithPreviewData
    capture
    (%doc PreviewRuntimeShowcase.Blueprint)
    args

def PreviewRuntimeShowcase.siteSingle : Informal.SiteBuild := fun capture args =>
  Informal.PreviewManifest.blueprintMainWithPreviewData
    capture
    (%doc PreviewRuntimeShowcase.Blueprint)
    (args ++ ["--with-html-single", "--without-html-multi"])
