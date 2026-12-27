# Getting Started

This guide is the shortest path from copying the starter template to rendering,
previewing, and querying your first Blueprint site.

## What You Are Building

A standard Blueprint project has two moving parts:

1. **chapter modules** (and optional compiled Lean formalization modules tagged
   with `@[blueprint]`)
2. a **Blueprint top-level file** (`<Lib>/Blueprint.lean`) that assembles
   chapters and overview pages, discovered directly by `lake exe vbp build`

Projects that need custom layout, assets, or post-render hooks can add an
optional `<Lib>/Site.lean` module.

## 1. Copy the template and build

Copy [project_template/](../project_template/) into a new repository, refresh
its Lake manifest (the checked-in manifest points to `..` for in-repo CI), and
build:

```bash
cp -R /path/to/verso-blueprint/project_template my-blueprint
cd my-blueprint
lake update
lake exe vbp build
```

`lake exe vbp build` discovers `ProjectTemplate.Blueprint`
(`ProjectTemplate/Blueprint.lean`), builds its imports with Lake, runs
`#blueprint_build` from a disposable non-module wrapper so whole-project capture
has full imported artifacts, and writes the HTML site to `_out/site/html-multi/`.
To preview the site locally in a browser:

```bash
lake exe vbp build --serve
```

To also generate TeX and compile `_out/site/pdf/main.pdf` (requires a local
`lualatex`-compatible engine; pass `--pdf-engine <cmd>` to override):

```bash
lake exe vbp build --pdf
```

The template also ships `./scripts/ci-pages.sh`, which runs `lake exe vbp build`
and checks that the main HTML, manifest, and HTML-cache outputs exist (the same
check run by `.github/workflows/pages.yml`).

After building, you can inspect the generated site with `vbp`:

```bash
lake exe vbp discover
lake exe vbp query stats
lake exe vbp query work-queue
```

## 2. Configure the package name and policies

Open [project_template/lakefile.lean](../project_template/lakefile.lean). It
defines `package ProjectTemplate` and `lean_lib ProjectTemplate` (no separate
generator `lean_exe` target is needed) and sets three Blueprint options in
`leanOptions` (shown below renamed to `MyProject`):

```lean
leanOptions := #[
  ⟨`experimental.module, true⟩,
  ⟨`weak.verso.blueprint.project, "MyProject"⟩,
  ⟨`weak.verso.blueprint.externalCode.strictResolve, true⟩,
  ⟨`weak.verso.blueprint.policies,
    "[{\"kind\":\"formalization\",\"sourceOrigin\":\"MyProject\",\"sourceFormat\":\"verso\",\"targetOrigin\":\"MyProject\",\"targetFormat\":\"lean\"}]"⟩
]
```

- `weak.verso.blueprint.project` sets the canonical logical project name shared
  across all chapters and the generator.
- `weak.verso.blueprint.externalCode.strictResolve` turns unresolved or
  ambiguous `(lean := "...")` references into elaboration errors instead of
  warnings, catching renamed declarations early in CI.
- `weak.verso.blueprint.policies` declares the default correspondence policy
  between your Verso prose and Lean formalization. Update both options together
  when renaming `ProjectTemplate` so the origin names stay aligned.

> [!TIP]
> Adding a Blueprint to an existing Mathlib repository instead of starting from
> a blank template? Follow
> [Adding a Blueprint to an Existing Mathlib Project](guides/existing-mathlib-project.md)
> for `require mathlib` ordering, Mathlib linter suppression, nested-subpackage
> setup, and GitHub Pages cache warming.

## 3. Recognize the four Verso forms

If you are new to Verso, four constructs cover almost everything in the starter
project:

- `#doc (Manual) "Title" =>` starts a Verso Manual document module
- `{include 0 Some.Module}` includes a chapter module into the top-level file
- `{includeBlueprintModule 0 Some.Formalization (title := "...")}` turns an
  imported Lean module's `@[blueprint]` declarations into a generated chapter
- `:::definition "label_1"` / `:::theorem "label_2"` / `:::proof "label_2"`
  define Blueprint blocks

## 4. Understand labels and dependencies

Author-chosen labels (such as `addition_spec` or `addition_right_identity`)
identify nodes across chapters, graphs, summaries, code attachments, and
metadata exports. Pick stable labels early.

- **`{uses "addition_spec"}[]`** records a mathematical dependency edge and
  renders a cross-link (an empty `[]` payload auto-fills text such as
  `Theorem N`). Forward references are resolved automatically at build time.
- **`{bpref "addition_spec"}[]`** renders a link to a Blueprint node without
  adding a dependency edge.
- **Metadata-only dependencies:** add `(uses := "addition_spec, addition_comm")`
  on a statement or proof block when an edge has no prose anchor. Statement and
  proof blocks render separate `uses` chips.
- **Compiled Lean connections:** attach an inline ```` ```lean "label" ````
  block, link an existing declaration via `(lean := "Nat.add_assoc")`, or tag
  compiled declarations with `@[blueprint]` / `@[blueprint "label"]` and
  optional `(autoDeps := true)`.

See the [Blueprint Manual](MANUAL.md) for edge intents (`intent`/`uses_intent`),
origins (`origin`/`uses_origin`), and
[automatic dependency inference](guides/lean-integration.md#automatic-dependency-inference).

## 5. Walk through the starter files

See [project_template/README.md](../project_template/README.md) for the full
file layout. The starter modules illustrate the core authoring patterns:

- [Addition.lean](../project_template/ProjectTemplate/Chapters/Addition.lean)
  and
  [Multiplication.lean](../project_template/ProjectTemplate/Chapters/Multiplication.lean):
  `:::definition`, `:::theorem`, and `:::proof` blocks, `{uses ...}[]` links,
  inline Lean and Rust code blocks, `(lean := "Nat.add_assoc")` links to
  existing declarations, `:::source_document` provenance, and group/author/tag
  metadata.
- [Formalization/Addition.lean](../project_template/ProjectTemplate/Formalization/Addition.lean):
  ordinary Lean module with `@[blueprint "label" (uses := [...])]` declarations.
- [Collatz.lean](../project_template/ProjectTemplate/Chapters/Collatz.lean):
  `{blueprint_node ...}` grafted views (full and compact statement/proof
  facets) plus an intentionally unfinished `sorry` proof so the first graph and
  summary show an in-progress state.
- [Blueprint.lean](../project_template/ProjectTemplate/Blueprint.lean): top-level
  document combining `{include}`, `{includeBlueprintModule}`,
  `{blueprint_graph}`, and `{blueprint_summary}`. Every file in
  `ProjectTemplate/` uses Lean's `module` system — no `Site.lean` or top-level
  non-module `*Main.lean` is needed. When you run `lake exe vbp build`, `vbp`
  discovers `ProjectTemplate.Blueprint` automatically and generates a disposable
  non-module wrapper in `/tmp` that imports `VersoBlueprint.Site` and
  `ProjectTemplate.Blueprint`, then runs `#blueprint_build` with
  `Informal.buildSite`, so whole-project Blueprint capture receives transitive
  `.olean.private` and `.olean.server` artifacts (proof/definition bodies,
  declaration source ranges, and compiled docstrings) while rendering executes
  outside term elaboration. Add an optional `<Lib>/Site.lean` only if you want
  custom layout, assets, or post-render hooks (see
  [The Site Module](guides/build-and-options.md#the-site-module)).
  `captureRenderModel` and `#blueprint_build` raise an error if invoked from
  inside a `module` file.
  Inline Lean code blocks inside `module` chapters are elaborated in public
  scope so documented declarations keep their written names and stay visible to
  importing modules (definitions remain non-exposed unless marked `@[expose]`,
  so later `module` chapters cannot unfold them by default). External
  declaration popups retain full hover docstrings at capture time; imported
  hover docstrings inside inline Lean blocks and `{lean}`/`{name}` roles in
  `module` chapters await full module-system server hover support.

Always build sites through `lake exe vbp build` (pass `--site <Lib>` or
`--site <Module>:<decl>` if a package has multiple sites); `#blueprint_build`
refuses to run inside the Lean language server.

## 6. Adapt the template to your project

1. Rename `ProjectTemplate` in `lakefile.lean` (including both
   `weak.verso.blueprint.project` and `weak.verso.blueprint.policies`) and the
   module files (`ProjectTemplate.lean`, `ProjectTemplate/Blueprint.lean`).
2. Update the title in `Blueprint.lean`.
3. Replace the starter chapters (`Addition`, `Multiplication`, `Collatz`, and
   `Formalization/Addition`) with your own content while keeping the top-level
   and generator structure.

## Next Steps

- [Adding a Blueprint to an Existing Mathlib Project](guides/existing-mathlib-project.md):
  single-workspace and nested-subpackage recipes for Mathlib repositories
- [Documentation Index](README.md): full map of guides, APIs, and architecture
  docs
- [Blueprint Manual](MANUAL.md): complete authoring, rendering, option, and
  Infoview reference
- [Choosing an API](API.md#choosing-an-api) and
  [Graph Data APIs](reference/graph-and-graft.md#graph-data-apis): Lean integration and query
  contracts
