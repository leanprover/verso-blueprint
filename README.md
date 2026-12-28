# Verso Blueprint

Verso Blueprint is a Lean package for writing mathematical Blueprints in
[Verso](https://github.com/leanprover/verso).

A Blueprint project combines:

- informal mathematical exposition written in Verso Manual chapters
- links to inline Lean code, compiled `@[blueprint]` declarations, or existing
  Lean declarations
- optional foreign code blocks (Rust, Rocq, C, Isabelle, or custom languages)
  with optional offline Rosetta analysis replay
- optional external TeX or Markdown markup attachments and original-source
  provenance metadata for porting papers
- automatic progress tracking from Lean declaration status, including `sorry`
  and unverified dependencies
- interactive HTML dependency graphs, progress summaries, bibliographies,
  graftable node previews, Slides support, and optional PDF output

## Start Here

New to Verso Blueprint? Follow this order:

1. [project_template/README.md](./project_template/README.md): copyable starter
   project and file layout
2. [doc/GETTING_STARTED.md](./doc/GETTING_STARTED.md): first-site walkthrough
3. [doc/guides/existing-mathlib-project.md](./doc/guides/existing-mathlib-project.md):
   adding a Blueprint to an existing Mathlib repository
4. [doc/README.md](./doc/README.md): full audience-tiered documentation index
5. [doc/MANUAL.md](./doc/MANUAL.md): authoring, rendering, options, and editor
   reference
6. [doc/MIGRATION_v437.md](./doc/MIGRATION_v437.md): upgrading an existing
   project from `v4.36` to `v4.37`
7. [CHANGES.md](./CHANGES.md): summary of user-visible changes by release line
8. [doc/API.md](./doc/API.md): Lean integration APIs and site data contracts

### Quick start from the template

To create a standalone Blueprint outside this repository, copy
`project_template/`, refresh its Lake manifest (the checked-in manifest uses a
local path pin for in-repo CI), and build with `vbp`:

```bash
cp -R /path/to/verso-blueprint/project_template my-blueprint
cd my-blueprint
lake update
lake exe vbp build
```

To try the template directly inside a checkout of this repository without
touching its manifest, run `lake exe vbp build` inside `project_template/`.

`lake exe vbp build` writes the HTML site to `_out/site/html-multi/`. Pass
`--serve` to preview locally, or `--pdf` to also emit TeX and compile
`_out/site/pdf/main.pdf` via a local `lualatex`-compatible engine (no Python
helpers or system Graphviz installation are required).

After building, inspect planning and status data through `vbp`:

```bash
lake exe vbp query work-queue
lake exe vbp query stats
lake exe vbp query metadata
```

## Current Project Shape

A standard Blueprint project owns two parts:

- **chapter modules** containing the mathematical exposition and Blueprint
  directives
- a **Blueprint top-level file** (`<Lib>/Blueprint.lean`) that includes
  chapters, projected `@[blueprint]` modules, and overview pages
  (`{blueprint_graph}`, `{blueprint_summary}`), discovered directly by
  `lake exe vbp build`

Projects that customize layout, assets, extra post-render steps, or use a
non-`<Lib>.Blueprint` root module can add an optional **site module**
(`<Lib>/Site.lean` importing `VersoBlueprint.Site` and exporting
`def <Lib>.site : Informal.SiteBuild`).

Set your package's logical project name and formalization policy once in
`lakefile.lean`'s `leanOptions` (`weak.verso.blueprint.project` and
`weak.verso.blueprint.policies`), as shown in
[project_template/lakefile.lean](./project_template/lakefile.lean). See
[Getting Started](doc/GETTING_STARTED.md) for the full walkthrough.

## Core Capabilities at a Glance

### Directives, labels, and dependencies

Every Blueprint node has an author-chosen label driving cross-references, graph
nodes, summaries, code attachments, and metadata export. Use `{uses "label"}[]`
for mathematical dependencies and `{bpref "label"}[]` for prose links without
graph edges. Statement and proof directives track their dependencies
separately.

````md
:::author "jason" (name := "Jason Example")
:::

:::definition "addition_spec" (lean := "Nat.add, Nat.succ")
We write $`a + b` for the result of adding $`b` to $`a`.
:::

:::theorem "addition_right_identity" (owner := "jason") (priority := "high")
For every natural number $`n`, $`n + 0 = n` (see {uses "addition_spec"}[]).
:::

```lean "addition_right_identity"
theorem nat_add_zero_right (n : Nat) : n + 0 = n := by
  simp
```
````

### Connecting to Lean and foreign languages

- **Inline Lean:** attach a labeled ```` ```lean "label" ```` code block.
- **Attribute-first (`@[blueprint]`):** tag compiled Lean declarations with
  `@[blueprint]` or `@[blueprint "label"]`, project a whole module with
  `{includeBlueprintModule 0 MyProject.Formalization.Addition}`, or place a
  single node with `{blueprint_node "label"}`. Enable `(autoDeps := true)` or
  `set_option verso.blueprint.autoDeps true` to infer dependencies through
  unassociated helpers.
- **Existing declarations:** link compiled declarations with
  `(lean := "Nat.add_assoc, Nat.add_comm")`.
- **Foreign code & Rosetta:** attach labeled `rust`, `rocq`, `c`, `isabelle`,
  or `foreign` blocks. Standalone blocks use built-in highlighting; passing
  `--rosetta-bundle <file>` replays offline semantic highlighting, hovers,
  local links, and diagnostics (see
  [Rosetta API](doc/design/ROSETTA_API.md)).

### Nodes, realizations, and completeness

A Blueprint node names one mathematical concept and can carry multiple named
realizations (for example, a Verso statement, a Rocq source, and a Lean
formalization) with explicit translation and review relationships. Original
source provenance (`:::source_document` + span metadata) and porting-aid raw
markup (`tex`/`md` blocks) remain distinct from realizations and from rendered
views.

Automatic proof verification currently validates Lean declarations: `sorry`,
unverified dependencies, and missing assessments block completion. Inspect
declaration-level status with `lake exe vbp query status <label>` or
`why-not-complete <label>`. See
[Realizations and translations](doc/design/REALIZATIONS_AND_TRANSLATIONS.md)
and [Lean completeness evidence](doc/reference/completeness-and-realizations.md#lean-completeness-evidence).

### Interactive HTML, grafts, Slides, and Infoview

- **Interactive site:** chapter pages, interactive `{blueprint_graph}` (view
  switcher, legend, layout/packing controls, pinned or hover previews),
  `{blueprint_summary}`, and `{blueprint_bibliography}`.
- **Reuse & Slides:** graft nodes or facets anywhere with `{blueprint_node}`
  and build side-by-side Verso Slides decks.
- **Private VIR runtime:** pages and Slides ship with a matching private
  browser runtime powered by Lean code running through VIR (see
  [doc/VIR.md](./doc/VIR.md)). Rebuild site artifacts together with
  `lake exe vbp build`.
- **Editor Infoview:** importing `VersoBlueprint` registers the
  `BlueprintGraph`, statement preview, and document preview panels in the Lean
  Infoview (see [Editor Infoview Graph](doc/guides/editor-infoview.md#editor-infoview-graph)).

## Reference Blueprints

Reference blueprints are external projects built and validated as release
examples (configured in `branch-policy.json` and `tests/harness/projects.json`).
They demonstrate real-world output; use `project_template/` rather than a
reference blueprint when starting a new project.

Development takes place on `v4.37.0` (Lean `v4.37.1`). The reference catalog
validates Sphere Packing on `v4.37.0` with Lean `v4.37.0-rc2` and FLT on the
`v4.35.0` maintenance line with Lean `v4.35.0-rc3`. Each upstream project owns
its exact toolchain and pins; `project_template/` is validated as a CI fixture
on all maintained lines.

- [`ejgallego/verso-flt`](https://github.com/ejgallego/verso-flt),
  [rendered site for v4.35.0](https://leanprover.github.io/verso-blueprint/reference-blueprints/v4.35.0/verso-flt/)
- [`ejgallego/verso-sphere-packing`](https://github.com/ejgallego/verso-sphere-packing),
  [rendered site for v4.37.0](https://ejgallego.github.io/verso-sphere-packing/)

See the [published rendered artifact index](https://leanprover.github.io/verso-blueprint/)
and deployed test-fixture sites:
[categorized test blueprint index](https://leanprover.github.io/verso-blueprint/test-blueprints/),
[preview runtime showcase](https://leanprover.github.io/verso-blueprint/test-blueprints/preview_runtime_showcase/html-multi/),
and [visual inspection](https://leanprover.github.io/verso-blueprint/test-blueprints/visual_inspection/html-multi/).

## Documentation Map

Browse the full [Documentation Index](doc/README.md), or jump directly:

- **Users:** [project_template/README.md](./project_template/README.md),
  [doc/GETTING_STARTED.md](./doc/GETTING_STARTED.md),
  [doc/MANUAL.md](./doc/MANUAL.md),
  [doc/MIGRATION_v437.md](./doc/MIGRATION_v437.md),
  [doc/API.md](./doc/API.md#choosing-an-api)
- **Contributors & Maintainers:**
  [doc/CONTRIBUTING.md](./doc/CONTRIBUTING.md),
  [doc/MAINTAINER_GUIDE.md](./doc/MAINTAINER_GUIDE.md),
  [scripts/README.md](./scripts/README.md),
  [doc/DESIGN_RATIONALE.md](./doc/DESIGN_RATIONALE.md),
  [doc/VIR.md](./doc/VIR.md),
  [doc/ROADMAP.md](./doc/ROADMAP.md),
  [doc/roadmap/README.md](./doc/roadmap/README.md)

### Agent Helper Skill

The repository includes an agent-facing skill under
[`skills/verso-blueprint/`](./skills/verso-blueprint/) for local coding agents.

`lake exe vbp build` is the normal Blueprint generation interface for projects.
It discovers the project's `<Lib>.Site` module (or defaults to `<Lib>.Blueprint`
when no custom `Site.lean` is present), asks Lake to build its imports, and
runs `#blueprint_build` in a disposable non-module wrapper.
Treat `vbp` query JSON as an unstable agent interface, not a public
compatibility contract and not part of the documented integration API.

## Acknowledgements

Verso Blueprint builds on [Verso](https://github.com/leanprover/verso) and
[Lean 4](https://lean-lang.org/), and draws direct inspiration from:

- [Patrick Massot's Lean blueprints](https://github.com/PatrickMassot/leanblueprint)
- [LeanArchitect](https://github.com/hanwenzhu/LeanArchitect)
- Side-to-side blueprints by Eric Vergo
