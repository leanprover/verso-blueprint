import VersoBlueprint.Site
import PreviewRuntimeShowcase.Blueprint

def PreviewRuntimeShowcase.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite
    capture
    (%doc PreviewRuntimeShowcase.Blueprint)
    args

def PreviewRuntimeShowcase.siteSingle : Informal.SiteBuild := fun capture args =>
  Informal.buildSite
    capture
    (%doc PreviewRuntimeShowcase.Blueprint)
    (args ++ ["--with-html-single", "--without-html-multi"])
