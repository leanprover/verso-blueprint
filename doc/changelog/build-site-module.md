- [build] Replace `*Main.lean` generators with a `<Lib>/Site.lean` library
  module that imports `VersoBlueprint.Site` and calls `Informal.buildSite`.
  `lake exe vbp build` finds it, or select one with `--site` (#729).
