module

public import VersoBlueprint.Site
public import ProjectTemplate.Blueprint

public section

namespace ProjectTemplate

def site (capture : Informal.BlueprintCapture) (args : List String) : IO UInt32 :=
  Informal.buildSite capture (%doc ProjectTemplate.Blueprint) args

end ProjectTemplate
