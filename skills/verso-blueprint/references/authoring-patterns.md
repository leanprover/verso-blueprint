# Blueprint Authoring Patterns

## Project Shape

A standard project has:

- chapter modules with `#doc (Manual) ...` content
- a top-level Blueprint module that includes chapters and overview pages
- a generator entry point, usually `<Project>Main.lean`

Keep this structure unless the user asks for a project reorganization.

## Blocks And Labels

Blueprint nodes use stable labels:

```lean
:::definition "addition_spec"
...
:::

:::theorem "addition_assoc" (uses := "addition_spec")
...
:::

:::proof "addition_assoc"
...
:::
```

Use existing local styles for labels. Do not rename existing labels casually; labels drive links, graph nodes, summary entries, code associations, and generated metadata.

Common statement directives:

- `:::definition`
- `:::proposition`
- `:::lemma_`
- `:::theorem`
- `:::corollary`
- `:::proof`

## Dependencies

Use `{uses "target"}[]` or block-level `(uses := "target")` when the current node mathematically depends on `target`.

Use `{bpref "target"}[]` for prose references that should link but should not create graph edges.

Dependency metadata:

```lean
:::theorem "main_result" (uses := "technical_lemma") (uses_intent := "technical")
...
:::
```

Allowed intent values are `"regular"`, `"auxiliary"`, and `"technical"`. Author-written dependencies are normally manual; use automatic origin only when tooling generated the edge.

Statement and proof dependencies are separate. Add proof-only dependencies on the `:::proof` block, not on the statement block.

## Metadata

Follow existing metadata conventions:

```lean
:::author "project_author" (name := "Project Author")
:::

:::group "addition_core"
Core statements about addition.
:::

:::theorem "addition_right_identity"
  (parent := "addition_core")
  (owner := "project_author")
  (tags := "starter, arithmetic")
  (effort := "small")
  (priority := "high")
...
:::
```

Do not invent new metadata vocabularies in source files. Reuse owners, tags, priorities, and effort values already present unless the user asks for new policy.

## Lean, Rust, And TeX Attachments

Attach inline Lean code with a labeled code block:

````lean
```lean "addition_right_identity"
theorem nat_add_zero_right (n : Nat) : n + 0 = n := by
  simp
```
````

Link to existing compiled declarations with `(lean := "Nat.add_assoc")`.

Attach Rust or raw TeX with labeled code blocks only when the project already uses those surfaces or the user asks for them:

````lean
```rust "ffi_helper"
pub fn ffi_helper(x: i32) -> i32 {
    x + 1
}
```
````

````lean
```tex "addition_right_identity"
\begin{theorem}
...
\end{theorem}
```
````

## Docstrings And Prose Realizations

Lean declaration docstrings attached via `@[blueprint]` or adopted via
`(leanDocstring := "...")` register under the origin-based `docstring`
realization (`statement` role), with their syntax format (`markdown` or `verso`)
recorded in `context.language`. Authored directive bodies (`:::theorem`,
`:::definition`, etc.) register under `verso` (`statement` role), and
`:::proof` bodies register under `verso` (`proof` role).

Authored `verso` statements and Lean `docstring` realizations coexist cleanly in
either registration order. When both are present on a node, the authored `verso`
statement takes default display precedence while both realizations remain
independently addressable for correspondence claims and reviews. Pass
`@[blueprint (docstring := false)]` when attaching multiple declarations to one
node or opting a declaration's docstring out of Blueprint capture.

## Editing Checklist

Before editing, inspect the neighboring chapter and top-level Blueprint module. After editing, run:

```bash
lake exe vbp build
```

`vbp build` is the correctness boundary for normal source edits. Use
`lake exe vbp check` separately when auditing persisted, copied, or externally
supplied generated output. When reporting changes, name the labels changed,
dependency edges added or removed, and any remaining diagnostics.
