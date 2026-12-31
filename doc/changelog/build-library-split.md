- [build] Split `VersoBlueprint` into separate authoring (`VersoBlueprintAuthoring`),
  widget (`VersoBlueprintWidget`), CLI-support (`VersoBlueprintCliSupport`),
  site (`VersoBlueprintSite`), embedded page-asset (`VersoBlueprintSiteAssets`),
  and non-default proof-only (`VersoBlueprintLaws`) Lake libraries so browser
  asset and site edits do not rebuild authoring modules, `vbp`, or user
  chapters. `import VersoBlueprint` re-exports authoring and Infoview widgets
  only (`import VersoBlueprint.Authoring` omits widgets for headless modules);
  custom `<Lib>/Site.lean` modules import `VersoBlueprint.Site`, wrapper/build
  callers import `VersoBlueprint.SiteBuild`, lightweight manifest readers import
  `VersoBlueprint.PreviewManifest.Index` (or `PreviewManifest.Data`), and custom
  graft renderers import `VersoBlueprint.Graft.Render`.
