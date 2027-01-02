- [api] Missing external requests and selected declarations with the same
  name now keep separate rows. In `vbp query status`, missing requests remain
  in `sourceDeclarationSnapshots` with `present: false`. Only selections can
  appear in `validation.externalDeclarationChecks`. Use Lean spelling,
  including quotes, to match declaration names across queries.
- [fix] An unresolved proof no longer hides a separately selected theorem
  of the same name or makes its checked statement appear missing. The proof
  request remains open until its own reference resolves.
