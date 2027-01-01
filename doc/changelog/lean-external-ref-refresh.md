- [lean] Create `Informal.makeExternalRefRefresher opts workspaceRoot lakeSources?` in
  `CoreM` once per capture, then apply the returned function to each reference
  in `IO`. This replaces the declaration prepass (`ExternalRefEnvFacts`) and
  the one-off source-link helpers (#777).
