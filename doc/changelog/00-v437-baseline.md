- [lean] Support Lean `v4.37.1`, migrate the `VersoBlueprint` library and user
  blueprints to the Lean module system, and adopt VIR native readers (#525,
  #595, #667, #696, #699).

- [realizations] Rearchitect Blueprint assessment around captured realizations,
  4-tuple realization keys, `vbp-binding-sha256-v6` bound reviews, explicit
  translation policies, expected review bindings on frontier requirements, and
  policy-driven completion counts (#508, #537, #547, #556, #628, #698).

- [cli] Add `vbp serve`, subcommand help, `vbp query frontier`,
  `vbp query prose-backlog` (with `--ready-only`), `vbp query diagnostics`,
  `vbp query realizations`, `vbp query node-compact`, `vbp query outstanding`,
  `vbp query why-not-complete`, filtered `vbp query labels`, canonical and
  public label resolution, canonical `href` projections, and
  realization-scoped navigation (#529, #555, #561, #562, #584, #608, #641,
  #655, #719).

- [build] Publish Blueprint sites and slide decks transactionally with
  `.vbp-generated.json` directory markers, validate preview references and
  chunks strictly during `vbp build`, retire `vbp check` and delayed/resumed
  HTML modes, and share one ordered Blueprint stylesheet per Manual layout
  (#643, #649, #654, #673, #674).

- [ui] Redesign Blueprint blocks, metadata panels, relation chips, and popups
  within the Manual style; render typed VersoCast prose and declaration
  snippets (with per-panel hover portals) across pages, popups, grafts, and
  Slides; list open work concerning each node on its card; and report Lean
  status on headings without statement code (#509, #526, #549, #587, #626,
  #629, #632, #675, #690, #691).

- [infoview] Add the interactive Lean Infoview Blueprint panel combining a
  theme-aware live dependency graph, live chapter preview, and statement
  preview at Lean declarations (#563, #582, #606, #607, #619, #621).

- [graph] Select project labels directly in `{blueprint_graph}` blocks, add
  directional dependency cones, focus highlighting, and readable node labels
  (#589, #599).

- [rosetta] Integrate native Rosetta offline replay for Rust, Rocq, C, and
  Isabelle code blocks, and project live Rosetta semantic tokens, hovers, and
  diagnostics onto foreign code panels (#553, #597, #618).

- [vir] Move page UI, popup engine, external markup selection, graph IDs, and
  manifest resolution into Lean VIR; emit content-hashed chunk stores for
  declaration snippets, typed preview bodies, and realization documents (#532,
  #550, #558, #575, #578, #689, #693).

- [perf] Monotonically grow certified-closed `sorry` inspection regions, skip
  unneeded native fingerprints during render capture, reuse decoded
  declaration chunks and group tables, and resolve metadata commands before
  spawning (#538, #652, #658, #660, #669, #711).

- [docs] Rework entry, authoring, API, realization, maintainer, Mathlib
  onboarding, and migration documentation, and add `scripts/check_docs.py`
  (#676, #677, #678, #681, #682, #701).
