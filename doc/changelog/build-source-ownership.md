- [build] Keep declaration links and inline source locations on the file
  selected by Lake when unrelated libraries contain same-named files.
  Custom site builders pass the supplied `BlueprintCapture` through to rendering
  or update it with `{ capture with model := updatedModel }`. Standalone
  renderers use `Informal.BlueprintCapture.standalone model`.
