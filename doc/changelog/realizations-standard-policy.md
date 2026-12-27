- [realizations] Replace the JSON policy setting with `verso.blueprint.standardPolicy`.
  The standard Verso-to-Lean rule is on by default and adds to imported rules.
  Replace `"[]"` with `false` and move custom rules to an imported Lean module
  (#735).
