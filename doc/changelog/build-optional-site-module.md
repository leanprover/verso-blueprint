- [build] Make `<Lib>/Site.lean` optional: `lake exe vbp build` and
  `vbp discover` now default to `<Lib>.Blueprint` when no custom site or legacy
  Main file is present, and `project_template/` no longer needs a `Site.lean`
  (#733).
