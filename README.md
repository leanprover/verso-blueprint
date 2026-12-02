# Verso Blueprint

Verso Blueprint is a Lean package for writing Blueprint documents in
[Verso](https://github.com/leanprover/verso).

A Blueprint project combines:

- informal mathematical exposition
- links to local Lean code or existing Lean declarations
- optional attached Rust code blocks on labeled nodes for mixed-language notes
- optional external TeX or Markdown markup attachments on labeled nodes to help
  port existing documents
- automatic tracking of formalization progress by analyzing the associated Lean
  code and declarations, including incomplete declarations such as `sorry`
- rendered overview pages such as dependency graphs and progress summaries
- HTML output with previews, navigation, and exported metadata

## Start Here

### Start a project

If you want to start a Blueprint project today, start here:

1. [project_template/README.md](./project_template/README.md)
2. [doc/GETTING_STARTED.md](./doc/GETTING_STARTED.md)
3. [doc/MANUAL.md](./doc/MANUAL.md)
4. [doc/MIGRATION_v437.md](./doc/MIGRATION_v437.md) if you are upgrading an
   existing Blueprint project from `v4.36` to `v4.37`
5. [doc/API.md](./doc/API.md) when you need documented Lean, generated-data, or
   browser integration APIs; start with
   [Choosing an API](./doc/API.md#choosing-an-api)

To copy the starter and build its rendered output before renaming the package
and modules:

```bash
cp -R project_template my-blueprint
cd my-blueprint
lake exe vbp build
```

This uses the checked-in Lake manifest and writes the HTML site under
`_out/site/html-multi/`. To preview the site locally, run
`lake exe vbp build --serve`. After that, follow the template README to rename
`ProjectTemplate` to your project name and replace the starter chapters.

After building, query the generated planning data through `vbp` rather than
reading generated JSON files directly:

```bash
lake exe vbp query work-queue
lake exe vbp query metadata
```

### See real examples

For larger Blueprints in use, see [Reference Blueprints](#reference-blueprints).

## Current Project Shape

Today a Blueprint project usually owns three things:

- chapter modules containing the mathematical content
- a Blueprint top-level file that assembles chapters and rendered overview pages
- a generator entry point that resolves forward references, computes metadata,
  and writes the generated output under `_out/`

Every module that registers Blueprint sources needs a stable logical project
name. Add `set_option verso.blueprint.project "MyProject"` after importing
Blueprint. To share the setting across producing modules, put
`weak.verso.blueprint.project` in the package's `leanOptions`. Use the same
canonical Lean name throughout the project. See the
[source project configuration](doc/MANUAL.md#compiled-code-tagged-with-blueprint).

`verso-blueprint` provides the Blueprint directives, rendering commands, preview
runtime, and support library code. The starter layout in
[project_template/](./project_template/) shows the recommended shape.
For the broader rendered artifact index, including published reference
blueprints and local test fixtures, see the
[published rendered artifact index](https://leanprover.github.io/verso-blueprint/).

By default, `lake exe vbp build` writes the HTML site under
`_out/site/html-multi/`. Passing `--pdf` also emits TeX and runs `lualatex` to
write `_out/site/pdf/main.pdf`; use `--pdf-engine <cmd>` for another
lualatex-compatible command.

## Nodes and realizations

A Blueprint node names one mathematical concept. It can have several named
realizations: for example, its original Verso statement, a Rocq development,
and a Lean formalization. Each realization keeps its own sources and language
context and one role, such as statement or proof; a translation is an explicit
relationship between realizations.

Source provenance, such as a paper citation or source span, remains distinct
from a realization. Rendered HTML and code previews are views, not additional
realizations. The current automatic checker validates Lean declarations. Other
languages can be represented as source or correspondence inputs, but Blueprint
does not yet claim to check their proofs or infer that they correspond to Lean.

Validation results also answer different questions. A Lean theorem can have a
complete native proof while its relationship to prose is unassessed or an
explicit prerequisite is unfinished. Blueprint reports only requirements that
were authored or selected; prose proofreading is optional unless a project
adds an assessment requirement. See the
[realization model](doc/design/REALIZATIONS_AND_TRANSLATIONS.md) and
[manual](doc/MANUAL.md) for the current authoring and query behavior.

## Core Features

### Labeled nodes and rich directives

Every Blueprint node is identified by a label such as `addition_spec` or
`addition_right_identity`. Those labels drive cross-references, graph nodes,
summary entries, code associations, external-markup associations, and metadata
export.

When roles such as `{uses "foo"}[]` or citations have an empty payload,
Blueprint can automatically render text such as `Theorem N`.
Metadata-only dependencies can be written on a block with
`(uses := "foo, bar")`; inline and metadata-only uses can also carry intent tags
such as `"regular"`, `"technical"`, or `"auxiliary"`, plus an origin of
`"manual"` or `"automatic"`. Statement and proof directives render separate
`uses` chips, so proof-only prerequisites can stay attached to the proof header
without being folded into the statement chip.

Typical directives look like:

- `:::definition "addition_spec" (lean := "Nat.add, Nat.succ")`
- `:::theorem "addition_right_identity" (owner := "jason") (priority := "high")`
- `:::proof "addition_right_identity"`

````md
:::definition "addition_spec" (lean := "Nat.add, Nat.succ")
We write $`a + b` for the result of adding $`b` to $`a`.
:::

:::theorem "addition_right_identity" (owner := "jason") (priority := "high")
For every natural number $`n`, adding zero on the right leaves it unchanged:
$`n + 0 = n`.
:::

```lean "addition_right_identity"
theorem nat_add_zero_right (n : Nat) : n + 0 = n := by
  simp
```
````

### Connecting to Lean

Blueprint supports three main ways to connect informal nodes to Lean:

- inline code with a labeled Lean code block
- compiled code tagged with `@[blueprint]` or
  `@[blueprint "addition_right_identity"]`
- existing declarations referenced with `(lean := "Nat.add_assoc")`

```lean
@[blueprint "addition_right_identity"]
theorem nat_add_zero_right (n : Nat) : n + 0 = n := by
  simp
```

The string selects a short, explicit Blueprint label. Omitting it uses the
declaration's qualified Lean name, so `@[blueprint] theorem
MyProject.nat_add_zero_right ...` is referenced as
`"MyProject.nat_add_zero_right"`. Attribute options remain available in the
bare form, for example `@[blueprint (uses := ["addition_spec"])]`.

After importing a Lean module containing tagged declarations, include one node
per distinct directly owned label as a source-ordered Manual part with:

```lean
{includeBlueprintModule 0 MyProject.Formalization.Addition (title := "Compiled Addition Results")}
```

The `import MyProject.Formalization.Addition` statement still belongs in the
Lean file header. When only one declaration should appear at a particular
location in an existing Manual chapter, place that node with:

```lean
{blueprint_node "addition_right_identity"}
```

The declaration docstring supplies the informal statement when present; without
one, Blueprint still renders a code-only node in either workflow. With
`set_option doc.verso true`, docstrings can use `{uses "label"}[]` to declare
statement dependencies and `{bpref "label"}[]` for links without edges. Put
proof dependencies on the attribute's `proofUses` option. Standard `doc.verso`
structure, including math, is preserved in both
the statement and the attached “Lean code for…” declaration panel. For the
precise dependency, prose, proof, metadata, and source-rendering boundaries, see
the Manual's
[“Attribute-first use-case matrix”](doc/MANUAL.md#attribute-first-use-case-matrix)
section.

Add `(autoDeps := true)` when a tagged declaration, labeled inline Lean block,
or `(lean := "...")` statement should infer statement/proof dependency edges to
Lean declarations that are already associated with Blueprint labels.
Inference follows unassociated helpers by default;
`set_option verso.blueprint.autoDeps.expandUntagged false` limits it to direct references.
You can also set
`set_option verso.blueprint.autoDeps true` for a file
or section, with local `(autoDeps := false)` available as an override. Inferred
edges are recorded with origin `"automatic"`; explicit `uses` and `proofUses`
entries remain manual unless written through the usual Blueprint dependency
syntax. Manual `{uses ...}` links remain available for prose-first Blueprint
nodes. Inference stops at each associated declaration; it does not flatten the
Blueprint graph by continuing through that declaration's own dependencies.
An empty inferred dependency list does not establish mathematical independence.
See [automatic dependency inference](doc/MANUAL.md#automatic-dependency-inference)
for the exact contract, registration timing, and a worked helper example.

```md
:::theorem "addition_assoc" (lean := "Nat.add_assoc, Nat.add_comm")
This informal node is linked to existing compiled Lean declarations.
:::
```

### Attached Rust code

Blueprint also supports labeled inline Rust code blocks:

````md
:::definition "ffi_helper"
Helper routine mirrored in Rust.
:::

```rust "ffi_helper"
pub fn ffi_helper(x: i32) -> i32 {
    x + 1
}
```
````

Current behavior:

- the Rust block attaches to the Blueprint node with the same label
- the rendered page shows an associated Rust code panel
- rendering uses a small built-in syntax highlighter
- Rust blocks do not currently affect Blueprint progress/status semantics
- Rust diagnostics and external Rust references are not part of the current surface

### Math, TeX, and external markup

Blueprint supports inline math such as ``$`n + 0 = n` `` and display math such as
``$$`\sum_{i=0}^{n} i = \frac{n(n+1)}{2}` ``. It also supports TeX preludes via
`tex_prelude` and best-effort KaTeX linting during elaboration. KaTeX is the
renderer used by the generated HTML.

Blueprint nodes can also carry raw external markup through labeled `tex` and
`md` code blocks. These blocks are Level 2 informal representations in the
model above, not original-source provenance by themselves:

````md
:::theorem "addition_right_identity"
For every natural number $`n`, $`n + 0 = n`.
:::

```tex "addition_right_identity"
\begin{theorem}\label{thm:addition-right-identity}
For every natural number $n$, adding zero on the right leaves it unchanged.
\end{theorem}
```

```md "addition_right_identity" (slot := proof)
This was imported from a Markdown proof sketch.
```
````

Labeled standalone `tex` and `md` blocks are exported as semantic
external-markup catalog entries. Generated preview data also includes a
rendered fragment backed by that external markup for markup-only entries:
Markdown is rendered by MD4Lean with raw HTML disabled and falls back to escaped
source if MD4Lean cannot render it, while TeX is shown as escaped source.
Pass `--external-markup-render source` to force escaped source text, or
`--external-markup-render none` to keep manifest-only entries without generated
HTML cache fragments. When the same label also has a rendered Blueprint
statement or proof, the raw markup is attached to that block's manifest entry
instead. Bodyless Blueprint directives that carry `(lean := ...)` still
contribute their Lean preview keys and code data to the exported manifest entry;
the generator warns if that metadata is ever dropped during manifest export.

These `ExternalMarkup` attachments are primarily a porting aid for existing TeX
or Markdown documents. They are stored on the labeled node, exported in the
Blueprint manifest, and are not rendered at the code-block location in the
output site by default. Use `slot` names such as `statement` and `proof` when
one Blueprint node corresponds to multiple informal markup witnesses.

Blueprint can separately record Level 1 original-source provenance for audit
tools. Declare a source document with `:::source_document` and attach node-local
source spans in a leading Verso metadata block:

````md
:::source_document "paper"
%%%
title := "Representation Theory"
kind := .pdf
pdf := "source/paper.pdf"
%%%
:::

:::lemma_ "addition_right_identity"
%%%
source := {
  document := "paper"
  spans := #[
    {
      page := "12"
      anchor := "lem:addition-right-identity"
      citation := "Lemma 2.1(1)"
      pdf := some { path := "source/pages/page-12.pdf" }
    }
  ]
}
%%%

For every natural number $`n`, $`n + 0 = n`.
:::
````

Current behavior: source provenance is exported in the Blueprint manifest as
`sourceDocuments` and per-entry `sources`. A sourced node shows a compact chip;
when an entry has exactly one source ref and that ref has one unique citation,
the chip says, for example, `source: Lemma 2.1(1)` rather than presenting the
citation as Blueprint's own generated number. Entries with multiple source refs
retain the `sources N` summary so that the chip does not hide aggregated
provenance.
Browser clients can resolve source-document ids with `loadSourceDocument`, load
the complete catalog with `loadSourceDocuments`, or join entry source refs with
declared documents using `resolveSourceMetadata` from `api/data.mjs` or
`api/preview.mjs`.
Manifest entries also carry source-location lookup results. Custom browser
clients can call `resolveLabel` for Blueprint labels or `resolveDeclaration`
for Lean declarations when they need jump-to-source targets.
Rich audit-interface rendering is planned separately.

### Rendering to HTML

Blueprint can render:

- chapter pages
- a dependency graph with `blueprint_graph`
- an overview and progress summary page with `blueprint_summary`
- a bibliography page with `blueprint_bibliography`
- math-enabled previews and cross-links
- associated Rust code panels for labeled inline Rust blocks

The graph page is interactive rather than static: it can expose a view switcher
for grouped graphs, a legend popover, a `Graph options` control for direction
and component-packing switches, and graph-node previews that can be configured
as pinned or hover panels with docked or anchored placement.

Progress is computed automatically from the status of the associated Lean code
and declarations, so the HTML summary and graph views stay aligned with the
formal side. In particular, incomplete Lean declarations such as `sorry`
contribute automatically to the reported progress state. Hidden or missing
verification information also blocks completion. For declaration-level truth,
rebuild current sources and use `lake exe vbp query status <label>`; the response
separates known holes from unverified coverage and includes both facets. See
[the completeness semantics](doc/API.md#lean-completeness-evidence).

### Metadata export

For common label, dependency, planning, and metadata queries, use
`lake exe vbp query`. Lower-level tools can also dump the complete semantic
manifest, its schema, and the rendered-fragment cache
(`blueprint-html-cache.json`) used by preview consumers. The cache includes the
hover payloads needed by cached Lean fragments. These are command-line flags
passed to the generator entry point, such as
`--dump-manifest`, `--dump-html-cache`, and `--dump-schema`. See
[doc/API.md](./doc/API.md) for the current generated-data contract.

### JavaScript API tooling

The browser APIs emitted under `-verso-data/api/` remain plain JavaScript ESM.
API documentation is written in JSDoc, rendered with Docdash, and TypeScript
checks the public API entrypoints plus their direct support modules with
`allowJs` and `checkJs`.
The generated-site public browser entrypoints are `api/preview.mjs`,
`api/data.mjs`, and `api/graph.mjs`; the other emitted JavaScript modules are
private runtime support chunks for those entrypoints and generated pages.
This first pass intentionally focuses on the custom-client API surface; broader
private runtime coverage and `noImplicitAny` tightening are follow-up cleanup
items. TypeScript users consume generated declaration files from `dist/types`;
those files are build artifacts and are not tracked in source.

Useful maintainer commands:

- `npm run typecheck`
- `npm run build:types`
- `npm run check:types`
- `npm run docs`
- `npm run check:docs`

The rendered API reference is deployed on GitHub Pages at
[leanprover.github.io/verso-blueprint/js-api/](https://leanprover.github.io/verso-blueprint/js-api/).
CI also uploads the same generated HTML as the `js-api-docs` artifact on each
`ci.yml` run for PR-local inspection.

Custom clients can import the generated preview module directly from a rendered
site:

```js
import { createPreview } from "./-verso-data/api/preview.mjs";

const preview = createPreview();
const container = document.querySelector("#target");
if (!container) throw new Error("Missing preview target");

await preview.renderNode(container, {
  label: "Chapter2:Problem2.11.6",
  externalMarkup: {
    prefer: [
      { language: "verso", slot: "statement" },
      {
        language: "markdown",
        slot: "original",
        render: async ({ raw }, target) => {
          target.replaceChildren(renderMarkdown(raw));
        }
      },
      { display: "source" }
    ]
  }
});
```

### Widget

The widget surface is experimental. Import `VersoBlueprint.Widget` explicitly if
you want to enable it.

## Reference Blueprints

Reference blueprints are known Blueprint projects that this repository builds
and publishes as release validation examples. They are useful for checking that
the renderer still works on real projects and for inspecting representative
generated output; they are not the starter template contract for new projects.

The current published catalog is selected from `branch-policy.json` and
`tests/harness/projects.json`; those files are the source of truth for which
reference projects publish on each Lean release line. Maintainers can inspect
the current checkout's selected projects with
`python3 -m scripts.blueprint_reference_harness projects`.

Each external Blueprint is published only for its intended current release.
[FLT](https://github.com/ejgallego/verso-flt) uses Lean `v4.35.0-rc3`, and
[Sphere Packing](https://github.com/ejgallego/verso-sphere-packing) uses
`v4.35.0-rc4`, both targeting the retained `v4.35.0` maintenance line.
Development now targets Lean `v4.36.0` on `v4.36.0`; external reference targets
will be added after their upstream projects have been updated and validated.
Their upstream Mathlib configurations determine each reference's exact
toolchain and dependency pins. Further reference updates follow their upstream
toolchains and validation. Noperthedron and Carleson are outside the published
catalog while they require the retired 4.34 line; they can return after
migration and validation on a maintained release. The in-repo starter template
is a CI fixture rather than a public reference entry; it is validated on both
maintained lines.

- [`ejgallego/verso-flt`](https://github.com/ejgallego/verso-flt),
  [rendered site for v4.35.0](https://leanprover.github.io/verso-blueprint/reference-blueprints/v4.35.0/verso-flt/)
- [`ejgallego/verso-sphere-packing`](https://github.com/ejgallego/verso-sphere-packing),
  [rendered site for v4.35.0](https://leanprover.github.io/verso-blueprint/reference-blueprints/v4.35.0/spherepackingblueprint/)

## Rendered Test Blueprints

The deployed test-fixture sites live under the GitHub Pages `test-blueprints`
tree:

- [categorized test blueprint index](https://leanprover.github.io/verso-blueprint/test-blueprints/)
- [preview runtime showcase](https://leanprover.github.io/verso-blueprint/test-blueprints/preview_runtime_showcase/html-multi/)
- [visual inspection](https://leanprover.github.io/verso-blueprint/test-blueprints/visual_inspection/html-multi/)

The distinction is:

- the categorized test blueprint index is the directory page for all local
  HTML-producing test fixtures
- `preview_runtime_showcase` and `visual_inspection` are standalone rendered
  sites listed in that directory

Most entries in the test blueprint index are curated doc-backed fixtures. The
standalone sites are different: each is a small Blueprint package. The showcase
serves the browser/runtime regression path and exercises richer cross-page
behavior in one place. The visual inspection site is for reviewing rendered
pages: each chapter lists what to check, and its dependency graph has the size
of a real project.

## Documentation

### User Documentation

Read these in order:

1. [project_template/README.md](./project_template/README.md): copyable starter
   project and file layout
2. [doc/GETTING_STARTED.md](./doc/GETTING_STARTED.md): first Blueprint walkthrough
3. [doc/MANUAL.md](./doc/MANUAL.md): authoring and rendering reference
4. [JavaScript API reference](https://leanprover.github.io/verso-blueprint/js-api/):
   browser-facing data, preview, graph, and shared type APIs
5. [doc/API.md](./doc/API.md): documented Lean, generated-data, and browser APIs.
   Start with [Choosing an API](./doc/API.md#choosing-an-api), then jump to
   [Browser ESM APIs](./doc/API.md#browser-esm-apis),
   [Graph Data APIs](./doc/API.md#graph-data-apis), or
   [Lean Graft and Render APIs](./doc/API.md#lean-graft-and-render-apis).

### Developer Documentation

6. [doc/CONTRIBUTING.md](./doc/CONTRIBUTING.md): contribution conventions for
   this repository
7. [doc/MAINTAINER_GUIDE.md](./doc/MAINTAINER_GUIDE.md): repository-local
   generation, validation, CI publication, and worktree workflow
8. [scripts/README.md](./scripts/README.md): lightweight guide to the
   repository scripts and harness entry points
9. [doc/DESIGN_RATIONALE.md](./doc/DESIGN_RATIONALE.md): architecture and design
   boundaries
10. [doc/ROADMAP.md](./doc/ROADMAP.md): active cleanup and follow-up work
11. [doc/roadmap/README.md](./doc/roadmap/README.md): scoped maintainer planning
   cards, upstream follow-up index, and card template
12. [doc/VIR.md](./doc/VIR.md): VIR resource API, generated-site selection,
    manifest resolver, and external-markup selection example

### Agent Helper Skill

The repository includes an agent-facing skill under
[`skills/verso-blueprint/`](./skills/verso-blueprint/) for Codex/Claude-style
local coding agents. The skill teaches agents to use `lake exe vbp ...` for
project discovery, build/serve previews, generated-data queries, and
post-edit checks.

`lake exe vbp build` is the normal Blueprint generation interface for projects.
It discovers the project generator and asks Lake to build its imports and run
it. Treat `vbp` query JSON as an unstable agent interface, not a public
compatibility contract and not part of the documented integration API.

### Maintainer CLI Split

The repository now uses two small maintainer CLIs instead of one large mixed
surface:

- `python3 -m scripts.blueprint_harness`
  Worktree creation, root release-branch checks, landing, and local coordination
- `python3 -m scripts.blueprint_reference_harness`
  Reference-project generation, validation, cache sync, editable reference
  checkouts, and prune operations

The shell wrappers under [`scripts/`](./scripts/) still front the common
reference-generation and validation flows.

## Acknowledgements

Verso Blueprint builds on:

- [Verso](https://github.com/leanprover/verso), the document system used to
  write and render Blueprint documents
- [Lean 4](https://lean-lang.org/), the language and tooling used to elaborate
  the document and connect it to formal code

Verso Blueprint has been directly inspired by previous blueprint projects:

- [Patrick Massot's Lean blueprints](https://github.com/PatrickMassot/leanblueprint)
- [LeanArchitect](https://github.com/hanwenzhu/LeanArchitect)
- Side to side blueprints by Eric Vergo

We are very grateful to the authors of these projects for their hard work and contributions to the Lean community.
