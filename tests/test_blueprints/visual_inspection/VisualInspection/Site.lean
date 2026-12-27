import VersoBlueprint.Site
import VisualInspection.Blueprint

def VisualInspection.site : Informal.SiteBuild := fun capture args =>
  Informal.buildSite
    capture
    (%doc VisualInspection.Blueprint)
    args
