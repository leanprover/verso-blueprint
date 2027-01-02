- [authoring] Default `verso.blueprint.externalCode.strictResolve` to `true` so
  unresolved or ambiguous `(lean := "...")` external Lean references fail
  chapter elaboration instead of logging a warning; opt out locally with
  `set_option verso.blueprint.externalCode.strictResolve false` when staging
  planned or forward declarations. In permissive mode an ambiguous name
  stays missing even when a root declaration matches its spelling. Empty or
  malformed entries now reject the whole list in either mode.
