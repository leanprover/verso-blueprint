- [realizations] With `autoDeps`, each Lean declaration now depends on the
  declarations it reaches, including those under the same Blueprint label.
  Unrelated proofs sharing a label no longer block one another. Explicit
  dependencies still apply across the declared group. A `-decl` exclusion
  still covers the associated label and origin on its axis. Mutually
  inductive types share external constructor dependencies without blocking
  each other, even when they have different labels.
