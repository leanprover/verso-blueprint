# Blueprint Authoring Patterns

## Project Shape

A standard project has:

- chapter modules with `#doc (Manual) ...` content
- a top-level Blueprint module (`<Lib>/Blueprint.lean`) that includes chapters
  and overview pages, discovered directly by `lake exe vbp build`
- an optional site module `<Lib>/Site.lean` exporting
  `def <Lib>.site : Informal.SiteBuild` only when customizing layout, assets,
  or extra post-render steps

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

For cross-package dependencies, a quoted Blueprint label (such as `(uses := "target")`, `{uses "target"}[]`, or `@[blueprint (uses := ["target"])]`) always selects the consuming package's origin, even when the producer's `@[blueprint]` declaration is imported; if the consuming package has no native realization for that label, selection can fail with `missing-realization` (or `planned-realization` when stubbed, or `unavailable-native-contract` when a Lean realization exists without ordinary declarations). To retain the producer package's origin on `@[blueprint]`, reference the imported Lean declaration directly without quotes (for example `(uses := [Producer.target])`), or rely on inferred declaration dependencies (`autoDeps := true`), which also preserve the target declaration's origin. Check `vbp query frontier <label>` and `vbp query diagnostics` / `vbp query stats` to verify cross-package selections did not fail with `missing-realization`, `planned-realization`, `unavailable-native-contract`, or `missing-node`.

When a Blueprint manual lives in a separate package from its sibling Lean theorem library (for example manual package `ProjectBlueprint` or `manual` importing Lean library `Project`), realization keys carry each declaration's owning package origin. Configure explicit `verso.blueprint.policies` naming `sourceOrigin` (the manual package) and `targetOrigin` (the Lean library package) so formalization obligations match the Lean library's owning origin rather than the manual's.

For metaprogrammed declarations created via `run_cmd` or custom elaborators that are attached to Blueprint nodes, register an explicit identifier selection range with `addDeclarationRangesFromSyntax fullName (← getRef) id` (passing the parsed `id : ident` token) so source-location lookup and snippet rendering resolve cleanly.

## Metadata

Follow existing metadata conventions:

```lean
:::author "project_author" (name := "Project Author")
:::

:::group "addition_core"
Addition basics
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

## Compiled `@[blueprint]` Declarations And Generated Module Chapters

Use `@[blueprint]` or `@[blueprint "label"]` on compiled Lean declarations to register Blueprint nodes directly from formalization modules. Projects normally set `verso.blueprint.project` in `lakefile.lean`, or per module with `set_option verso.blueprint.project "..."`:

```lean
import VersoBlueprint
open Informal
set_option doc.verso true
set_option verso.blueprint.project "Example"

/--
An interpolation space based on {uses "normed-space" (intent := "technical")}[].
See also {bpref "interpolation-example"}[the motivating example].
-/
@[blueprint "k-interpolation-space" (proofUses := ["completeness-lemma"])]
def interpolationSpace : Nat := 0
```

Key `@[blueprint]` rules:

- Bare `@[blueprint]` uses the declaration's qualified Lean name as its Blueprint label; `@[blueprint "label"]` assigns an explicit label.
- Supported options include `uses`, `proofUses`, `autoDeps := true` (infer dependencies from the compiled Lean declaration), and `docstring := false` (opt a declaration's docstring out of Blueprint capture).
- Triage metadata (`parent`, `owner`, `tags`, `effort`, `priority`, `pr_url`, `issue_url`) belongs on Blueprint statement blocks (`:::theorem`, `:::lemma_`, etc.), not on `@[blueprint]`.
- Include a regular Lean module as a generated Blueprint chapter inside a Manual document after importing it:

```lean
{includeBlueprintModule 0 MyProject.Formalization.Interpolation (title := "Interpolation Spaces")}
```

`{includeBlueprintModule}` emits distinct labels directly owned by `@[blueprint]` in that module in first attribute-application order; transitive modules must be named and included explicitly.

## Dependency Graph Block

Embed the interactive dependency graph in a Manual document with `{blueprint_graph}`:

```lean
{blueprint_graph}
{blueprint_graph (direction := LR) (pack := true)}
{blueprint_graph (preview := hover) (previewPlacement := anchored)}
```

## Docstrings And Prose Realizations

Lean declaration docstrings attached via `@[blueprint]` or adopted via
`(leanDocstring := "...")` register under the origin-based `docstring` (for
Markdown docstrings) or `versodocstring` (for Verso docstrings) realization
format with the `statement` role. Authored directive bodies (`:::theorem`,
`:::definition`, etc.) register under `verso` (`statement` role), and
`:::proof` bodies register under `verso` (`proof` role).

Authored `verso` statements and Lean docstring realizations (`docstring` or
`versodocstring`) coexist cleanly in either registration order. When both are present on a node, the authored `verso`
statement takes default display precedence while both realizations remain
independently addressable for correspondence claims and reviews. Pass
`@[blueprint (docstring := false)]` when attaching multiple declarations to one
node or opting a declaration's docstring out of Blueprint capture.

## Pairing `vbp` With `lean-beam`

When `lean-beam` (or another live Lean proof/elaboration tool) is available alongside `vbp`, keep their roles cleanly separated:

- Use `lean-beam` during active proof engineering for fast incremental Lean file elaboration, goal/tactic inspection, and local declaration checks without rebuilding the entire Blueprint site.
- Use `lake exe vbp build` and `lake exe vbp query ...` whenever you need Blueprint-level truth: cross-module dependency capture, `frontier` / `work-queue` / `prose-backlog` planning, completeness claims (`status <label>`), or HTML/PDF site generation.
- Use `lake exe vbp serve` to inspect an already-built `_out/site` in a browser without rerunning the generator.

## Editing Checklist

Before editing, inspect the neighboring chapter and top-level Blueprint module. After editing, run:

```bash
lake exe vbp build
```

`vbp build` is the correctness boundary: it fails instead of writing
inconsistent generated data. When reporting changes, name the labels changed,
dependency edges added or removed, and any remaining diagnostics.
