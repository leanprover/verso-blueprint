- [build] Split `VersoBlueprint` into separate authoring (`VersoBlueprintAuthoring`),
  widget (`VersoBlueprintWidget`), CLI-support (`VersoBlueprintCliSupport`), and
  site (`VersoBlueprintSite`) Lake libraries so browser asset and site edits do
  not rebuild authoring modules, `vbp`, or user chapters. `import VersoBlueprint`
  no longer exports `Site`, `SiteBuild`, `PreviewManifest`, `GraphApi`, `Rosetta`,
  `Resolve`, or `TraversalIndex`; custom `<Lib>/Site.lean` modules import
  `VersoBlueprint.Site`, and custom graft renderers import
  `VersoBlueprint.Graft.Render`.
